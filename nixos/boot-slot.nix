{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.venus.bootSlot;

  script = pkgs.writeShellScript "venus-boot-slot-success" ''
    set -u
    export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.util-linux ]}
    log=/nix/persistent/venus-boot-slot.log
    say() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*" >> "$log" 2>/dev/null || true; }

    has_bit() {
      local IFS=, b
      for b in ''${1#GUID:}; do
        [ "$b" = "$2" ] && return 0
      done
      return 1
    }

    resolve() {
      local slot=$1 link dev part disk
      link=/dev/disk/by-partlabel/boot_$slot
      [ -e "$link" ] || return 1
      dev=$(readlink -f "$link") || return 1
      part=''${dev##*[!0-9]}
      disk=''${dev%$part}
      [ -n "$part" ] && [ -b "$disk" ] || return 1
      printf '%s %s %s\n' "$slot" "$disk" "$part"
    }

    active=
    active_disk=
    active_part=
    active_attrs=

    for slot in a b; do
      info=$(resolve "$slot") || continue
      read -r s disk part <<< "$info"
      attrs=$(sfdisk --part-attrs "$disk" "$part" 2>/dev/null) || {
        say "ERROR read attrs boot_$slot"
        exit 1
      }
      if has_bit "$attrs" 50; then
        if [ -n "$active" ]; then
          say "ERROR multiple active slots"
          exit 1
        fi
        active=$slot
        active_disk=$disk
        active_part=$part
        active_attrs=$attrs
      fi
    done

    if [ -z "$active" ]; then
      say "ERROR no active slot"
      exit 1
    fi

    clean=''${active_attrs#GUID:}
    if has_bit "$active_attrs" 54 && ! has_bit "$active_attrs" 55; then
      echo "boot_$active already successful ($clean)"
      exit 0
    fi

    new=
    IFS=, read -ra bits <<< "$clean"
    for b in "''${bits[@]}"; do
      case "$b" in
        51|52|53|54|55) continue ;;
      esac
      [ -n "$b" ] || continue
      new="''${new:+$new,}$b"
    done
    new="''${new:+$new,}51,52,53,54"

    if ! sfdisk --part-attrs "$active_disk" "$active_part" "$new" >/dev/null 2>&1; then
      say "ERROR write attrs boot_$active ($new)"
      exit 1
    fi

    after=$(sfdisk --part-attrs "$active_disk" "$active_part" 2>/dev/null) || {
      say "ERROR readback boot_$active"
      exit 1
    }
    if has_bit "$after" 54 && ! has_bit "$after" 55; then
      say "marked boot_$active successful: was $clean, now ''${after#GUID:}"
      echo "boot_$active marked successful (''${after#GUID:})"
    else
      say "ERROR readback boot_$active: $after"
      exit 1
    fi
  '';
in
{
  options.venus.bootSlot = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Mark the active Qualcomm A/B slot successful in GPT attributes on boot.";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.venus-boot-slot-success = {
      description = "Mark the active venus boot slot successful";
      wantedBy = [ "multi-user.target" ];
      after = [ "local-fs.target" "venus-boot-sync.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.bash}/bin/bash ${script}";
        PrivateDevices = lib.mkForce false;
        PrivateTmp = lib.mkForce false;
        ProtectSystem = lib.mkForce false;
        ProtectHome = lib.mkForce false;
        DevicePolicy = lib.mkForce "auto";
        ReadWritePaths = lib.mkForce [ "/dev" "/nix/persistent" ];
        SystemCallFilter = lib.mkForce [ ];
        SystemCallArchitectures = lib.mkForce [ ];
        CapabilityBoundingSet = lib.mkForce [ "" ];
      };
    };
  };
}
