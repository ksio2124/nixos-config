{inputs, ...}: {
  flake.nixosModules.mailserver = {config, ...}: {
    sops.secrets = {
      "mailserver/hashedPasswordFile/k" = {};
      "mailserver/hashedPasswordFile/i" = {};
      "mailserver/hashedPasswordFile/c" = {};
      "mailtrap/api_token" = {};
    };
    containers.mailserver = {
      # Use the same nixpkgs pin for the container and the mailserver input.
      nixpkgs = inputs.nixpkgs-mailserver.outPath;
      autoStart = true;
      privateNetwork = true;
      hostAddress = "10.0.0.13";
      localAddress = "10.0.0.14";
      hostAddress6 = "fdcf:4b47:cf30:1::1";
      localAddress6 = "fdcf:4b47:cf30:1::2";
      privateUsers = "pick";
      extraFlags = [
        "--load-credential=mailserver-hashedPasswordFile-k:${config.sops.secrets."mailserver/hashedPasswordFile/k".path}"
        "--load-credential=mailserver-hashedPasswordFile-i:${config.sops.secrets."mailserver/hashedPasswordFile/i".path}"
        "--load-credential=mailserver-hashedPasswordFile-c:${config.sops.secrets."mailserver/hashedPasswordFile/c".path}"
        "--load-credential=mailtrap-api-token:${config.sops.secrets."mailtrap/api_token".path}"
        "--bind=/mypool/mailserver/vmail:/mypool/mailserver/vmail:idmap"
        "--bind=/mypool/mailserver/dkim:/mypool/mailserver/dkim:idmap"
        "--bind=/mypool/mailserver/dovecot:/mypool/mailserver/dovecot:idmap"
        "--bind-ro=/var/lib/acme/mail.ksio2124.com:/var/lib/acme/mail.ksio2124.com:idmap"
      ];

      config = {lib, ...}: {
        imports = [
          inputs.nixos-mailserver.nixosModules.mailserver
        ];

        # Container networking
        networking = {
          useHostResolvConf = false;
          nameservers = ["10.0.0.13"];
          firewall = {
            enable = true;
            allowedTCPPorts = [
              25
              465
              587
              993
              995
            ];
          };
        };

        services.postfix = {
          settings.main = {
            relayhost = ["[live.smtp.mailtrap.io]:587"];
            smtp_tls_security_level = lib.mkForce "encrypt";
            smtp_sasl_auth_enable = "yes";
            smtp_sasl_password_maps = "hash:/etc/postfix/sasl_passwd";
            smtp_sasl_security_options = "noanonymous";
            smtp_sasl_tls_security_options = "noanonymous";
            # The private IPv6 link is for internal clients. Keep outbound
            # SMTP on IPv4 while using Mailtrap as the smarthost.
            smtp_address_preference = "ipv4";
          };
          mapFiles."sasl_passwd" = "/run/mailserver-secrets/sasl_passwd";
        };

        # Generate Postfix's password map at runtime so the API key never
        # enters the Nix store. postfix-setup compiles the map immediately
        # after this pre-start hook runs.
        systemd.services.postfix-setup.preStart = ''
          token="$(cat /run/credentials/@system/mailtrap-api-token)"
          umask 077
          printf '%s\n' "[live.smtp.mailtrap.io]:587 api:$token" > /run/mailserver-secrets/sasl_passwd
        '';
        systemd.tmpfiles.rules = [
          "d /run/mailserver-secrets 0750 root root -"
          "C /run/mailserver-secrets/hashedPasswordFile-k 0444 root root - /run/credentials/@system/mailserver-hashedPasswordFile-k"
          "C /run/mailserver-secrets/hashedPasswordFile-i 0444 root root - /run/credentials/@system/mailserver-hashedPasswordFile-i"
          "C /run/mailserver-secrets/hashedPasswordFile-c 0444 root root - /run/credentials/@system/mailserver-hashedPasswordFile-c"
        ];

        # System
        system.stateVersion = "25.05";
        time.timeZone = "America/Los_Angeles";

        # Mailserver configuration
        mailserver = {
          enable = true;
          stateVersion = 5;
          fqdn = "mail.ksio2124.com";
          domains = ["ksio2124.com"];

          # Use ACME certs from host (bind-mounted)
          x509 = {
            certificateFile = "/var/lib/acme/mail.ksio2124.com/fullchain.pem";
            privateKeyFile = "/var/lib/acme/mail.ksio2124.com/key.pem";
          };

          # DKIM signing
          dkim = {
            enable = true;
            keyDirectory = "/mypool/mailserver/dkim";
            defaults.selector = "mail";
          };
          # dkimSigning = true;
          # dkimSelector = "mail";
          # dkimKeyDirectory = "/mypool/mailserver/dkim";

          # External storage paths
          storage = {
            path = "/mypool/mailserver/vmail";
            uid = 5000;
            gid = 5000;
            owner = "virtualMail";
            group = "virtualMail";
          };

          # Dovecot index directory
          indexDir = "/mypool/mailserver/dovecot";

          # Accounts
          # loginAccounts = {
          #   "k@ksio2124.com" = {
          #     hashedPasswordFile = "/run/credentials/@system/mailserver-hashedPasswordFile-k";
          #   };
          # };
          accounts = {
            "k@ksio2124.com" = {
              hashedPasswordFile = "/run/mailserver-secrets/hashedPasswordFile-k";
            };
            "i@ksio2124.com" = {
              hashedPasswordFile = "/run/mailserver-secrets/hashedPasswordFile-i";
            };
            "c@ksio2124.com" = {
              hashedPasswordFile = "/run/mailserver-secrets/hashedPasswordFile-c";
            };
          };

          # Enable recommended protocols
          listeners.submissions.enable = true; # Port 465
          listeners.imaps.enable = true; # Port 993

          # System contact
          systemContact = "postmaster@ksio2124.com";
        };
        # systemd.services.containers-mailserver = {
        #   requires = ["acme-mail.ksio2124.com.service"];
        #   after = [
        #     "nginx.service"
        #     "acme-mail.ksio2124.com.service"
        #   ];
        # };
      };
    };
  };
}
