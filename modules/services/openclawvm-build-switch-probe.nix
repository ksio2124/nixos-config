_: let
  host = "192.168.76.1";
  guest = "192.168.76.2";
  port = 18087;
  route = "/build-switch-probe";
  response = "themis-build-switch-dry-run";
in {
  flake.nixosModules.hostThemis = {pkgs, ...}: let
    responder = pkgs.writeText "openclawvm-probe.py" ''
      import sys
      from http.server import BaseHTTPRequestHandler, HTTPServer

      class ProbeHandler(BaseHTTPRequestHandler):
          def setup(self):
              self.request.settimeout(3)
              super().setup()

          def do_GET(self):
              if self.path != "${route}":
                  self.send_error(404)
                  return
              body = b"${response}"
              self.send_response(200)
              self.send_header("Content-Type", "text/plain")
              self.send_header("Content-Length", str(len(body)))
              self.end_headers()
              self.wfile.write(body)

      with HTTPServer((sys.argv[1], int(sys.argv[2])), ProbeHandler) as server:
          server.serve_forever()
    '';
  in {
    networking.firewall.extraInputRules = ''
      iifname "virbr-openclaw" ip saddr ${guest} ip daddr ${host} tcp dport ${toString port} accept
    '';

    systemd.services.openclawvm-build-switch-probe = {
      description = "Dummy build-switch probe for the OpenClaw VM";
      wantedBy = ["multi-user.target"];
      after = ["network-online.target" "libvirtd.service"];
      unitConfig.StartLimitIntervalSec = 0;
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 ${responder} ${host} ${toString port}";
        DynamicUser = true;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        Restart = "on-failure";
        RestartSec = "5s";
      };
    };
  };

  flake.nixosModules.hostOpenclawvm = {pkgs, ...}: {
    environment.systemPackages = [
      (pkgs.writeShellApplication {
        name = "themis-build-switch-probe";
        runtimeInputs = [pkgs.curl];
        text = ''
          reply=$(curl --noproxy '*' --fail --silent --show-error \
            --connect-timeout 2 --max-time 5 \
            'http://${host}:${toString port}${route}')
          if [[ "$reply" != '${response}' ]]; then
            echo 'Unexpected reply from Themis' >&2
            exit 1
          fi
          echo 'Themis acknowledged the probe. No build or switch ran.'
        '';
      })
    ];
  };
}
