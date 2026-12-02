{
  pkgs,
  pkgs-unstable,
  lib,
  ...
}:
{
  # once a day: back up todoist tasks, then if an "unactionable" project
  # exists, ask claude haiku to flag anything outside it that isn't a real
  # action and move it in. script lives at an absolute path so it's
  # editable without a rebuild.
  systemd.user.services.todoist-unactionable-sweep = {
    Unit.Description = "backup todoist tasks and sweep unactionable ones";
    Service = {
      Type = "oneshot";
      Environment = "PATH=${
        lib.makeBinPath [
          pkgs-unstable.todoist-cli
          pkgs.claude-code
          pkgs.jq
          pkgs.coreutils
          pkgs.bash
          pkgs.gnugrep
        ]
      }";
      ExecStart = "${pkgs.bash}/bin/bash /home/richard/dotfiles/scripts/todoist-unactionable-sweep.sh";
      SyslogLevel = "warning";
      SyslogIdentifier = "todoist-unactionable-sweep";
    };
  };

  systemd.user.timers.todoist-unactionable-sweep = {
    Unit.Description = "run todoist-unactionable-sweep once a day";
    Timer = {
      OnCalendar = "*-*-* 20:00:00";
      Persistent = true; # catch up if the laptop was asleep/off at 20:00
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
