// SPDX-License-Identifier: GPL-2.0-only
/*
 * Secure non-pixel context bank for the gen1 encoder.
 *
 * The SM8350 encoder firmware touches HFI_BUFFER_INTERNAL_PERSIST through the
 * secure non-pixel stream ID (0x2104), also in non-secure sessions. The
 * downstream driver always allocates that buffer from the CP_NON_PIXEL secure
 * heap and maps it on the secure_non_pixel context bank, inside the
 * non-pixel range given to TrustZone. With no context for that stream ID the
 * first frame's DMA hits an unmatched SID and the SoC resets.
 *
 * The child DT node "non-pixel" carries the stream ID and the VM. Its page
 * tables are shared with that VM by arm-smmu-qcom (qcom,iommu-vmid); here the
 * buffer is shared with the VM too and mapped at an address in the non-pixel
 * range.
 */

#include <linux/dma-mapping.h>
#include <linux/firmware/qcom/qcom_scm.h>
#include <linux/genalloc.h>
#include <linux/iommu.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/of_device.h>
#include <linux/platform_device.h>

#include "iris_buffer.h"
#include "iris_core.h"
#include "iris_non_pixel.h"

static bool non_pixel_persist = true;
module_param(non_pixel_persist, bool, 0444);
MODULE_PARM_DESC(non_pixel_persist,
		 "map the encoder persist buffer on the secure non-pixel context (default: on)");

/*
 * Who may use the persist buffer once it's handed over. The downstream driver
 * gives it to the CP_NON_PIXEL VM alone (secure heap); TrustZone refuses a
 * copy that stays writable from HLOS.
 */
enum iris_np_share {
	IRIS_NP_VM_ONLY,	/* VM RW */
	IRIS_NP_HLOS_RW_VM_RW,	/* HLOS RW, VM RW */
	IRIS_NP_HLOS_R_VM_RW,	/* HLOS R, VM RW */
	IRIS_NP_SHARE_MAX,
};

static uint non_pixel_share = IRIS_NP_VM_ONLY;
module_param(non_pixel_share, uint, 0644);
MODULE_PARM_DESC(non_pixel_share,
		 "persist buffer owners: 0 VM only (default), 1 HLOS RW + VM RW, 2 HLOS R + VM RW");

static int iris_non_pixel_setup(struct iris_core *core)
{
	const struct tz_cp_config *cp = core->iris_platform_data->tz_cp_config_data;
	struct platform_device_info info = {};
	struct iommu_domain *domain;
	struct platform_device *pdev;
	struct device_node *np;
	u32 vmid;
	int ret;

	if (!non_pixel_persist || !cp ||
	    !core->iris_platform_data->tz_cp_config_data_size)
		return 0;

	np = of_get_child_by_name(core->dev->of_node, "non-pixel");
	if (!np)
		return 0;

	/* From here on, the encoder must not run without the context */
	core->np_required = true;

	if (of_property_read_u32(np, "qcom,iommu-vmid", &vmid)) {
		of_node_put(np);
		return -EINVAL;
	}

	info.fwnode = of_fwnode_handle(np);
	info.parent = core->dev;
	info.name = "iris-non-pixel";
	info.id = PLATFORM_DEVID_AUTO;
	info.dma_mask = DMA_BIT_MASK(32);

	pdev = platform_device_register_full(&info);
	if (IS_ERR(pdev)) {
		of_node_put(np);
		return PTR_ERR(pdev);
	}
	pdev->dev.of_node = np;

	ret = of_dma_configure(&pdev->dev, np, true);
	if (ret) {
		dev_err(core->dev, "non-pixel: dma configure failed: %d\n", ret);
		goto err_unregister;
	}

	domain = iommu_paging_domain_alloc(&pdev->dev);
	if (IS_ERR(domain)) {
		ret = PTR_ERR(domain);
		dev_err(core->dev, "non-pixel: no iommu domain: %d\n", ret);
		goto err_unregister;
	}

	ret = iommu_attach_device(domain, &pdev->dev);
	if (ret) {
		dev_err(core->dev, "non-pixel: attach failed: %d\n", ret);
		goto err_domain;
	}

	core->np_iova = gen_pool_create(PAGE_SHIFT, -1);
	if (!core->np_iova) {
		ret = -ENOMEM;
		goto err_detach;
	}

	ret = gen_pool_add(core->np_iova, cp->cp_nonpixel_start, cp->cp_nonpixel_size, -1);
	if (ret)
		goto err_pool;

	core->np_dev = &pdev->dev;
	core->np_domain = domain;
	core->np_vmid = vmid;
	dev_info(core->dev, "non-pixel context ready (VM %u, %#x-%#x)\n", vmid,
		 cp->cp_nonpixel_start, cp->cp_nonpixel_start + cp->cp_nonpixel_size - 1);

	return 0;

err_pool:
	gen_pool_destroy(core->np_iova);
	core->np_iova = NULL;
err_detach:
	iommu_detach_device(domain, &pdev->dev);
err_domain:
	iommu_domain_free(domain);
err_unregister:
	platform_device_unregister(pdev);
	of_node_put(np);
	return ret;
}

void iris_non_pixel_init(struct iris_core *core)
{
	int ret = iris_non_pixel_setup(core);

	if (ret)
		dev_warn(core->dev,
			 "non-pixel context unavailable (%d): hardware encoding disabled\n", ret);
}

void iris_non_pixel_deinit(struct iris_core *core)
{
	struct device_node *np;

	if (!core->np_dev)
		return;

	np = core->np_dev->of_node;
	gen_pool_destroy(core->np_iova);
	iommu_detach_device(core->np_domain, core->np_dev);
	iommu_domain_free(core->np_domain);
	platform_device_unregister(to_platform_device(core->np_dev));
	of_node_put(np);
	core->np_dev = NULL;
	core->np_domain = NULL;
	core->np_iova = NULL;
}

bool iris_non_pixel_wants(struct iris_core *core, struct iris_buffer *buf, bool encoder)
{
	return core->np_required && encoder && buf->type == BUF_ARP;
}

static int iris_non_pixel_share(struct iris_core *core, phys_addr_t phys, size_t size,
				enum iris_np_share share)
{
	struct qcom_scm_vmperm perms[2];
	u64 src = BIT(QCOM_SCM_VMID_HLOS);
	unsigned int n = 0;

	if (share == IRIS_NP_HLOS_RW_VM_RW)
		perms[n++] = (struct qcom_scm_vmperm){ QCOM_SCM_VMID_HLOS, QCOM_SCM_PERM_RW };
	else if (share == IRIS_NP_HLOS_R_VM_RW)
		perms[n++] = (struct qcom_scm_vmperm){ QCOM_SCM_VMID_HLOS, QCOM_SCM_PERM_READ };
	perms[n++] = (struct qcom_scm_vmperm){ core->np_vmid, QCOM_SCM_PERM_RW };

	return qcom_scm_assign_mem(phys, size, &src, perms, n);
}

static int iris_non_pixel_unshare(struct iris_core *core, phys_addr_t phys, size_t size,
				  enum iris_np_share share)
{
	struct qcom_scm_vmperm perm = { QCOM_SCM_VMID_HLOS, QCOM_SCM_PERM_RWX };
	u64 src = BIT(core->np_vmid);

	if (share != IRIS_NP_VM_ONLY)
		src |= BIT(QCOM_SCM_VMID_HLOS);

	return qcom_scm_assign_mem(phys, size, &src, &perm, 1);
}

int iris_non_pixel_alloc(struct iris_core *core, struct iris_buffer *buf)
{
	enum iris_np_share share = READ_ONCE(non_pixel_share);
	size_t size = PAGE_ALIGN(buf->buffer_size);
	unsigned int order = get_order(size);
	dma_addr_t dma;
	struct page *page;
	unsigned long iova;
	phys_addr_t phys;
	int ret;

	/* Without it the firmware's first frame would reset the SoC */
	if (!core->np_domain)
		return -ENODEV;
	if (share >= IRIS_NP_SHARE_MAX)
		return -EINVAL;

	page = alloc_pages(GFP_KERNEL | __GFP_ZERO, order);
	if (!page)
		return -ENOMEM;
	phys = page_to_phys(page);
	size = PAGE_SIZE << order;

	/* Push the zeroes out of the CPU caches before the device owns it */
	dma = dma_map_page(core->dev, page, 0, size, DMA_BIDIRECTIONAL);
	if (dma_mapping_error(core->dev, dma)) {
		ret = -ENOMEM;
		goto err_free;
	}
	dma_unmap_page(core->dev, dma, size, DMA_BIDIRECTIONAL);

	ret = iris_non_pixel_share(core, phys, size, share);
	if (ret) {
		dev_err(core->dev, "non-pixel: assign to VM %u (mode %u) failed: %d\n",
			core->np_vmid, share, ret);
		goto err_free;
	}

	iova = gen_pool_alloc(core->np_iova, size);
	if (!iova) {
		ret = -ENOMEM;
		goto err_unshare;
	}

	ret = iommu_map(core->np_domain, iova, phys, size, IOMMU_READ | IOMMU_WRITE, GFP_KERNEL);
	if (ret)
		goto err_iova;

	buf->kvaddr = page_address(page);
	buf->device_addr = iova;
	buf->non_pixel = true;
	buf->np_share = share;
	dev_info(core->dev, "non-pixel: persist %zu bytes at %#lx (mode %u)\n", size, iova, share);

	return 0;

err_iova:
	gen_pool_free(core->np_iova, iova, size);
err_unshare:
	if (iris_non_pixel_unshare(core, phys, size, share)) {
		dev_err(core->dev, "non-pixel: can't reclaim %pa, leaking it\n", &phys);
		return ret;
	}
err_free:
	__free_pages(page, order);
	return ret;
}

void iris_non_pixel_free(struct iris_core *core, struct iris_buffer *buf)
{
	size_t size = PAGE_SIZE << get_order(PAGE_ALIGN(buf->buffer_size));
	phys_addr_t phys = virt_to_phys(buf->kvaddr);

	iommu_unmap(core->np_domain, buf->device_addr, size);
	gen_pool_free(core->np_iova, buf->device_addr, size);

	if (iris_non_pixel_unshare(core, phys, size, buf->np_share)) {
		dev_err(core->dev, "non-pixel: can't reclaim %pa, leaking it\n", &phys);
		return;
	}
	free_pages((unsigned long)buf->kvaddr, get_order(size));
}
