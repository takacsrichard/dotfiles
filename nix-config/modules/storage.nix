{ pkgs, ... }:
{
  fileSystems."/mnt/hdd" = {
    device = "/dev/disk/by-uuid/00FD-8196";
    fsType = "exfat";
    options = [
      "uid=1000"
      "gid=100"
      "nofail"
      "noauto"
    ];
  };

  fileSystems."/mnt/ssd" = {
    device = "/dev/disk/by-uuid/6AE7-F045";
    fsType = "exfat";
    options = [
      "uid=1000"
      "gid=100"
      "nofail"
      "noauto"
    ];
  };

  systemd.tmpfiles.rules = [
    "d /mnt/hdd 0755 richard users -"
    "d /mnt/ssd 0755 richard users -"
  ];

  environment.systemPackages = with pkgs; [
    exfatprogs
    e2fsprogs
    btrfs-progs
  ];

  # Btrfs: monthly scrub for data integrity (only need to list / since all
  # subvolumes are on the same device)
  services.btrfs.autoScrub = {
    enable = true;
    interval = "*-*-1 16:00:00";
    fileSystems = [ "/" ];
  };
  # journald drops info-level stdout (MaxLevelStore=4 below), so log at
  # warning instead or we can never tell if a scrub found/fixed errors
  systemd.services."btrfs-scrub--".serviceConfig.SyslogLevel = "warning";

  # Btrfs: twice-a-month balance to reclaim space from partially-empty block
  # groups (dusage=70 rewrites chunks that are <70% full). No upstream NixOS
  # module for this yet, so declared by hand following the same pattern as
  # services.btrfs.autoScrub.
  systemd.timers."btrfs-balance-root" = {
    description = "regular btrfs balance timer on /";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-1,15 16:00:00";
      AccuracySec = "1d";
      Persistent = true;
    };
  };
  systemd.services."btrfs-balance-root" = {
    description = "btrfs balance on /";
    documentation = [ "man:btrfs-balance(8)" ];
    conflicts = [
      "shutdown.target"
      "sleep.target"
    ];
    before = [
      "shutdown.target"
      "sleep.target"
    ];
    serviceConfig = {
      Type = "oneshot";
      Nice = 19;
      IOSchedulingClass = "idle";
      # journald drops info-level stdout (MaxLevelStore=4 below), so log at
      # warning instead or failures show up with no reason
      SyslogLevel = "warning";
      ExecStart = "${pkgs.btrfs-progs}/bin/btrfs balance start -dusage=70 /";
    };
  };

  # Trim: builtin NixOS module, weekly by default; explicit here for clarity
  services.fstrim = {
    enable = true;
    interval = "weekly";
  };
  # same journald info-level filtering issue as the other two jobs above
  systemd.services.fstrim.serviceConfig.SyslogLevel = "warning";

  # putzfrau: twice-a-month cleanup of caches, nix generations, etc. (see
  # ~/sys/sys/putzfrau.sh). Persistent=true catches up a missed run if the
  # laptop was off at the scheduled time.
  systemd.timers."putzfrau" = {
    description = "twice-a-month putzfrau cleanup timer";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-1,15 11:00:00";
      AccuracySec = "1h";
      Persistent = true;
    };
  };

  systemd.services."putzfrau" = {
    description = "putzfrau cleanup";
    path = [
      "/run/wrappers"
    ]
    ++ (with pkgs; [
      bash
      restic
      docker
      python3
      go
      nodejs
      uv
      procps
    ]);
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      Nice = 19;
      IOSchedulingClass = "idle";
      Environment = "HOME=/home/richard";
      # journald drops info-level stdout (MaxLevelStore=4 below), so log this
      # unit's output at warning instead or failures show up with no reason
      SyslogLevel = "warning";
      ExecStart = "/home/richard/sys/jobs/putzfrau.sh";
    };
  };

  nix.gc = {
    automatic = true;
    dates = "*-*-1,15 03:15:00";
    options = "--delete-older-than 30d";
  };
  nix.optimise = {
    automatic = true;
    dates = [ "*-*-1,15 03:15:00" ];
  };

  # trim richard's `nix profile` history (separate from nix.gc above, which
  # only collects garbage - this drops old profile generations themselves)
  systemd.services."nix-profile-wipe-history" = {
    description = "trim richard's nix profile history older than 60 days";
    path = [ pkgs.nix ];
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      Nice = 19;
      SyslogLevel = "warning";
      ExecStart = "${pkgs.nix}/bin/nix profile wipe-history --older-than 60d";
    };
  };
  systemd.timers."nix-profile-wipe-history" = {
    description = "twice-a-month nix profile history trim";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "*-*-1,15 03:15:00";
      Persistent = true;
    };
  };

  # journald: uncapped size, no retention time. SystemKeepFree=0 means
  # journald won't reserve any free space either - deliberate, but means the
  # journal can in theory grow until the disk is actually full.
  services.journald.extraConfig = ''
    SystemKeepFree=0
    MaxLevelStore=6
  '';

  # weekly automated `nix flake update` + rebuild, same as running
  # `just update` manually and answering "N" to the R/RStudio prompt.
  # Waking the laptop from a full poweroff isn't possible on this hardware
  # (no S5 RTC wake path - see BIOS/ACPI research), so this just fires if
  # the laptop happens to be on/awake at the scheduled time, and catches up
  # on next boot otherwise (Persistent=true).
  systemd.services."nixos-update" = {
    description = "weekly automated nix flake update + rebuild";
    path = [
      "/run/wrappers"
    ]
    ++ (with pkgs; [
      bash
      just
      nix
      coreutils
    ]);
    serviceConfig = {
      Type = "oneshot";
      User = "richard";
      Environment = "HOME=/home/richard";
      SyslogLevel = "warning";
      WorkingDirectory = "/home/richard/dotfiles";
      ExecStart = "${pkgs.bash}/bin/bash -c 'echo N | just update'";
    };
  };
  systemd.timers."nixos-update" = {
    description = "sunday 2am automated update";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnCalendar = "Sun *-*-* 02:00:00";
      Persistent = true;
    };
  };

  # Btrfs: hourly snapshots of /home via snapper
  # persistentTimer ensures one snapshot runs on next boot if laptop was off
  services.snapper.persistentTimer = true;
  services.snapper.configs.home = {
    SUBVOLUME = "/home";
    ALLOW_USERS = [ "richard" ];
    TIMELINE_CREATE = true;
    TIMELINE_CLEANUP = true;
    TIMELINE_MIN_AGE = 1800;
    TIMELINE_LIMIT_HOURLY = "6";
    TIMELINE_LIMIT_DAILY = "3";
    TIMELINE_LIMIT_WEEKLY = "2";
    TIMELINE_LIMIT_MONTHLY = "1";
  };
}
