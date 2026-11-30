{ config, pkgs, ... }:
{
  age.secrets.gmail-app-password = {
    file = ../../secrets/gmail-app-password.age;
    owner = "richard";
    mode = "0400";
  };

  programs.msmtp = {
    enable = true;
    accounts.gmail = {
      auth = true;
      tls = true;
      host = "smtp.gmail.com";
      port = 587;
      from = "takacsrichard121@gmail.com";
      user = "takacsrichard121@gmail.com";
      passwordeval = "cat ${config.age.secrets.gmail-app-password.path}";
    };
  };

  # weekly status email - currently just a stub ("test <kernel version>").
  # real content (disk %, smartctl, boot count, nom build-time stats, etc.)
  # gets added to scripts/weekly-report.sh later.
  systemd.services."weekly-report" = {
    description = "weekly status email";
    path = [
      "/run/wrappers"
    ]
    ++ (with pkgs; [
      bash
      msmtp
      coreutils
      python3
      procps
      gnugrep
      systemd
      upower
      nix
      nvd
      btrfs-progs
      gawk
    ]);
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      SyslogLevel = "warning";
      ExecStart = "/home/richard/dotfiles/scripts/weekly-report.sh";
    };
  };
  systemd.timers."weekly-report" = {
    description = "send weekly status email every monday 8am";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "Mon *-*-* 08:00:00";
      Persistent = true;
    };
  };

  # email whenever any systemd unit fails - poll-and-diff every 5min rather
  # than per-unit OnFailure= wiring, so it also catches units we don't
  # explicitly manage (docker, udev-triggered units, etc). can't alert on its
  # own failure (e.g. if msmtp/network itself is what's broken) - same blind
  # spot any self-hosted alerting has without an external dead-man's-switch.
  systemd.services."notify-failed-units" = {
    description = "email on newly-failed systemd units";
    path = with pkgs; [
      bash
      msmtp
      coreutils
      gawk
      gnused
      systemd
    ];
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      StateDirectory = "notify-failed-units";
      SyslogLevel = "warning";
      ExecStart = "/home/richard/dotfiles/scripts/notify-failed-units.sh";
    };
  };
  systemd.timers."notify-failed-units" = {
    description = "check for newly-failed systemd units every 5min";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "5min";
      Persistent = true;
    };
  };
}
