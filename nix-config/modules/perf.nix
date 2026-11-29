{ pkgs, ... }:
{
  # sar/sadf access to CPU%/RAM/swap history for the weekly report - tools
  # were already installed (home.nix) but nothing was actually collecting.
  services.sysstat.enable = true;

  systemd.services."temp-logger" = {
    description = "log max CPU/mobo temp every 5min";
    path = with pkgs; [
      bash
      lm_sensors
      jq
      coreutils
      gawk
    ];
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      Nice = 19;
      SyslogLevel = "warning";
      ExecStart = "/home/richard/dotfiles/scripts/temp-logger.sh";
    };
  };
  systemd.timers."temp-logger" = {
    description = "sample temp every 5min";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*:0/5";
      Persistent = true;
    };
  };

  systemd.services."battery-snapshot" = {
    description = "daily battery full-capacity snapshot";
    path = with pkgs; [
      bash
      upower
      gnugrep
      coreutils
    ];
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      SyslogLevel = "warning";
      ExecStart = "/home/richard/dotfiles/scripts/battery-snapshot.sh";
    };
  };
  systemd.timers."battery-snapshot" = {
    description = "daily battery capacity snapshot";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 23:50:00";
      Persistent = true;
    };
  };

  systemd.services."upower-history-preserve" = {
    description = "preserve upower battery history before its 7-day prune";
    path = with pkgs; [
      bash
      coreutils
    ];
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      SyslogLevel = "warning";
      ExecStart = "/home/richard/dotfiles/scripts/upower-history-preserve.sh";
    };
  };
  systemd.timers."upower-history-preserve" = {
    description = "preserve upower history every 4h";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 0/4:00:00";
      Persistent = true;
    };
  };

  # .snapshots du is slow (minutes - scans every reflinked file across all
  # btrfs snapshots), so it's cached daily here rather than computed live in
  # the weekly report.
  systemd.services."storage-size-snapshot" = {
    description = "daily nix-store/.snapshots size snapshot";
    path = [
      "/run/wrappers"
    ]
    ++ (with pkgs; [
      bash
      coreutils
      btdu
    ]);
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      Nice = 19;
      IOSchedulingClass = "idle";
      SyslogLevel = "warning";
      ExecStart = "/home/richard/dotfiles/scripts/storage-size-snapshot.sh";
    };
  };
  systemd.timers."storage-size-snapshot" = {
    description = "daily storage size snapshot";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-* 05:30:00";
      Persistent = true;
    };
  };
}
