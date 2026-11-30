{
  inputs,
  ...
}: {
  flake.nixosModules.openclawvmHost = {pkgs, ...}: let
    stateDir = "/var/lib/openclawvm";
    bridge = "virbr-openclaw";
    domain = inputs.nixvirt.lib.domain.writeXML {
      type = "kvm";
      name = "openclawvm";
      uuid = "ebaf233e-6887-4faa-955b-0aee9847d3f4";
      memory = {
        count = 8;
        unit = "GiB";
      };
      vcpu.count = 2;
      cpu.mode = "host-passthrough";
      os = {
        type = "hvm";
        arch = "x86_64";
        machine = "q35";
        loader = {
          readonly = true;
          type = "pflash";
          path = pkgs.OVMF.firmware;
        };
        nvram = {
          template = pkgs.OVMF.variables;
          path = "${stateDir}/OVMF_VARS.fd";
        };
        boot.dev = "hd";
      };
      features = {
        acpi = {};
        apic = {};
      };
      on_poweroff = "destroy";
      on_reboot = "restart";
      on_crash = "restart";
      devices = {
        emulator = "/run/libvirt/nix-emulators/qemu-system-x86_64";
        disk = [
          {
            type = "file";
            device = "disk";
            driver = {
              name = "qemu";
              type = "qcow2";
              discard = "unmap";
            };
            source.file = "${stateDir}/root.qcow2";
            target = {
              dev = "vda";
              bus = "virtio";
            };
          }
        ];
        interface = [
          {
            type = "network";
            source.network = "openclawvm";
            mac.address = "52:54:00:76:00:02";
            model.type = "virtio";
          }
        ];
        serial = [
          {
            type = "pty";
            target.port = 0;
          }
        ];
        console = [
          {
            type = "pty";
            target = {
              type = "serial";
              port = 0;
            };
          }
        ];
        channel = [
          {
            type = "unix";
            target = {
              type = "virtio";
              name = "org.qemu.guest_agent.0";
            };
          }
        ];
        rng = {
          model = "virtio";
          backend = {
            model = "random";
            source = "/dev/urandom";
          };
        };
      };
    };
    network = inputs.nixvirt.lib.network.writeXML {
      name = "openclawvm";
      uuid = "96516f35-9318-461c-9405-20de2389c5f1";
      bridge = {
        name = bridge;
        stp = false;
        delay = 0;
      };
      # NixOS owns forwarding/NAT so it composes with Themis's nftables firewall.
      forward.mode = "open";
      ip = {
        address = "192.168.76.1";
        prefix = 24;
        dhcp = {
          range = {
            start = "192.168.76.2";
            end = "192.168.76.254";
          };
          host = {
            mac = "52:54:00:76:00:02";
            name = "openclawvm";
            ip = "192.168.76.2";
          };
        };
      };
    };
  in {
    imports = [inputs.nixvirt.nixosModules.default];

    virtualisation.libvirt = {
      enable = true;
      connections."qemu:///system" = {
        # NixVirt owns this connection's complete domain/network lists.
        # Add future system-libvirt VMs here too. Leave storage pools unmanaged.
        domains = [
          {
            definition = domain;
            active = true;
            restart = false;
          }
        ];
        networks = [
          {
            definition = network;
            active = true;
            restart = false;
          }
        ];
      };
    };
    virtualisation.libvirtd = {
      qemu = {
        package = pkgs.qemu_kvm;
        runAsRoot = false;
      };
      onShutdown = "shutdown";
      shutdownTimeout = 100;
    };

    networking.nat.internalInterfaces = [bridge];
    networking.firewall.interfaces.${bridge} = {
      # The guest reaches Headscale through Themis's HTTPS reverse proxy.
      allowedTCPPorts = [53 443];
      allowedUDPPorts = [53 67];
    };

    # Only initial disk provisioning needs imperative work. Libvirt creates
    # missing NVRAM from its template and manages the VM lifecycle thereafter.
    systemd.services.openclawvm-disk = {
      description = "Provision the independent OpenClaw VM disk once";
      before = ["nixvirt.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "qemu-libvirtd";
        Group = "qemu-libvirtd";
        StateDirectory = "openclawvm";
        StateDirectoryMode = "0700";
        UMask = "0077";
      };
      script = ''
        if [ ! -e ${stateDir}/root.qcow2 ]; then
          if [ ! -r ${stateDir}/bootstrap.qcow2 ]; then
            echo 'Missing /var/lib/openclawvm/bootstrap.qcow2; see README for provisioning instructions.' >&2
            exit 1
          fi
          cp --reflink=auto --sparse=always ${stateDir}/bootstrap.qcow2 ${stateDir}/root.qcow2.tmp
          chmod 0600 ${stateDir}/root.qcow2.tmp
          ${pkgs.qemu_kvm}/bin/qemu-img resize ${stateDir}/root.qcow2.tmp 64G
          mv ${stateDir}/root.qcow2.tmp ${stateDir}/root.qcow2
        fi
      '';
    };
    systemd.services.nixvirt = {
      requires = ["openclawvm-disk.service"];
      after = ["openclawvm-disk.service"];
    };
  };
}
