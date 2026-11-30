{
  config,
  pkgs,
  lib,
  ...
}:
let
  vpnBypassCidrs = [
    "137.208.0.0/16" # wu.ac.at (AS1776)
    "99.84.91.0/24" # canvas.wu.ac.at -> wu-vanity.instructure.com (CloudFront range A)
    "65.9.130.0/24" # canvas.wu.ac.at -> wu-vanity.instructure.com (CloudFront range B)
    "193.22.104.0/23" # willhaben.at (AS34798)
    "207.241.224.2" # archive.org
    "207.241.237.3" # web.archive.org
  ];
  # TODO
  bypassAddScript = pkgs.writeShellScript "atvpn-bypass-add" ''
    for cidr in ${lib.concatStringsSep " " vpnBypassCidrs}; do
      ip rule add to "$cidr" table main priority 100 || true
    done
    resolvectl revert atvpn || true
  '';

  bypassDelScript = pkgs.writeShellScript "atvpn-bypass-del" ''
    for cidr in ${lib.concatStringsSep " " vpnBypassCidrs}; do
      ip rule del to "$cidr" table main priority 100 || true
    done
  '';

  # eduroam (802.1x) can take longer than network-online.target waits for,
  # so wg-quick can start before wlp1s0 actually has a default route -- the
  # first handshake gets lost with no route to the endpoint and the tunnel
  # comes up wedged. poll for a real default route first.
  waitForRouteScript = pkgs.writeShellScript "atvpn-wait-for-route" ''
    for _ in $(seq 1 30); do
      ip route show default | grep -q . && exit 0
      sleep 1
    done
    echo "atvpn-wait-for-route: no default route after 30s, starting anyway" >&2
  '';

  # manually-downloaded proton wireguard configs, one server each, all
  # started on demand via vpnm (never autostart, that's just atvpn)
  extraVpns = [
    "chinavpn"
    "hkvpn"
    "indiavpn"
    "nlvpn"
    "russianvpn"
    "sgvpn"
    "skvpn"
    "swissvpn"
    "taiwanvpn"
    "usvpn"
    "icevpn"
    "javpn"
    "pavpn"
    "sevpn"
  ];
in
{
  age.identityPaths = [
    "/etc/ssh/ssh_host_ed25519_key"
    "/etc/ssh/ssh_host_rsa_key"
    "/home/richard/.ssh/id_ed25519"
  ];

  age.secrets = {
    "atvpn.conf" = {
      file = ../../secrets/atvpn.conf.age;
      mode = "0600";
    };
    "atvpn_pf.conf" = {
      file = ../../secrets/atvpn_pf.conf.age;
      mode = "0600";
    };
    "huvpn.conf" = {
      file = ../../secrets/huvpn.conf.age;
      mode = "0600";
    };
    "huvpn_pf.conf" = {
      file = ../../secrets/huvpn_pf.conf.age;
      mode = "0600";
    };
  }
  // builtins.listToAttrs (
    map (n: {
      name = "${n}.conf";
      value = {
        file = ../../secrets/${n}.conf.age;
        mode = "0600";
      };
    }) extraVpns
  );

  networking.wg-quick.interfaces = {
    atvpn = {
      autostart = true;
      configFile = config.age.secrets."atvpn.conf".path;
    };
    atvpn_pf = {
      autostart = false;
      configFile = config.age.secrets."atvpn_pf.conf".path;
    };
    huvpn = {
      autostart = false;
      configFile = config.age.secrets."huvpn.conf".path;
    };
    huvpn_pf = {
      autostart = false;
      configFile = config.age.secrets."huvpn_pf.conf".path;
    };
  }
  // lib.genAttrs extraVpns (n: {
    autostart = false;
    configFile = config.age.secrets."${n}.conf".path;
  });

  systemd.services."wg-quick-atvpn" = {
    restartIfChanged = false;
    stopIfChanged = false;
    # autostart still happens, just triggered by network-online.target
    # instead of multi-user.target -- so it fires once nm actually reports
    # online, but doesn't block the login prompt from waiting on it
    wantedBy = lib.mkForce [ "network-online.target" ];
    path = [ pkgs.iproute2 ];
    serviceConfig = {
      ExecStartPre = "${waitForRouteScript}";
      ExecStartPost = "${bypassAddScript}";
      ExecStopPre = "${bypassDelScript}";
    };
  };
}
