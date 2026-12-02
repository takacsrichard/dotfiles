{
  config,
  pkgs,
  pkgs-unstable,
  ...
}:
let
  dotfilesConfig = builtins.readDir ../.config;
  autoExcluded = [
    "systemd"
    "mimeapps.list"
    "fontconfig"
    "doublecmd"
  ];
  autoConfigEntries = builtins.listToAttrs (
    builtins.map (name: {
      name = ".config/${name}";
      value.source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.config/${name}";
    }) (builtins.filter (n: !builtins.elem n autoExcluded) (builtins.attrNames dotfilesConfig))
  );
in
{
  imports = [
    ./modules/firefox.nix
    ./modules/libreoffice.nix
    ./modules/paperless-dump.nix
    ./modules/organizer.nix
    ./modules/todoist-sweep.nix
  ];

  home.username = "richard";
  home.homeDirectory = "/home/richard";
  home.stateVersion = "24.05";
  targets.genericLinux.enable = true;

  home.packages = with pkgs; [
    # shell & CLI utilities
    ripgrep
    fd
    fzf
    zoxide
    zsh-fzf-tab
    bat
    sd
    jq
    yq-go
    tree
    less
    tldr
    bc
    libqalculate
    psmisc
    just
    tmux
    yazi
    doublecmd
    p7zip

    # system monitoring & disk usage
    fastfetch
    htop
    btop
    procs
    sysstat
    duf
    gdu
    btdu
    smartmontools
    btrfs-heatmap
    systemctl-tui

    # networking & downloads
    curl
    wget
    yt-dlp
    translate-shell
    qbittorrent
    libnatpmp

    # files, sync & backup
    rclone
    rsync
    restic
    syncthing

    # terminals & editors
    kitty
    alacritty
    neovim
    radian

    # development
    git
    gcc
    uv
    claude-code
    pkgs-unstable.antigravity-cli
    typst
    tinymist

    # hyprland desktop
    hyprlock
    hypridle
    wlogout
    waybar
    fuzzel
    rofimoji
    bluetui

    # screenshots & recording
    grim
    slurp
    wf-recorder

    # clipboard & passwords
    wl-clipboard
    rbw
    pinentry-qt

    # media & documents
    mpv
    swayimg
    zathura
    anki
    librsvg
    gapless

    # productivity
    pkgs-unstable.todoist-cli
  ];

  home.sessionVariables = {
    NIXOS_OZONE_WL = "1";
    EDITOR = "nvim";
    VISUAL = "nvim";
    FZF_TAB_SHARE = "${pkgs.zsh-fzf-tab}/share/fzf-tab";
  };

  programs.obsidian = {
    enable = true;

    vaults.notes.target = "Documents/Obsidian";
    defaultSettings.app = {
      alwaysUpdateLinks = true;
    };
  };

  programs.eza = {
    enable = true;
    enableZshIntegration = false;
  };

  programs.atuin = {
    enable = true;
    enableZshIntegration = true;
    settings = {
      update_check = false;
    };
  };

  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = false;
    syntaxHighlighting.enable = true;
    # home-manager's own defaults (append=false, extended=false) write the
    # whole history file fresh on every shell exit instead of appending
    # per-command, which is what collapsed ~10k old entries onto one bulk
    # timestamp on 2026-11-28. append+share+extended fixes that going
    # forward regardless of what atuin's init script happens to set.
    history = {
      size = 100000;
      save = 100000;
      append = true;
      share = true;
      extended = true;
      ignoreDups = true;
    };
    oh-my-zsh = {
      enable = true;
      theme = "";
      plugins = [
        "git"
        "extract"
      ];
    };
    initContent = ''
      # Token is only exported to the `gh` process itself, not the whole shell,
      # so other programs (and `ps`/env dumps) can't see it.
      gh() { GH_TOKEN="$(cat /run/agenix/gh-token 2>/dev/null)" command gh "$@"; }
      [ -f ~/dotfiles/.zshrc ] && source ~/dotfiles/.zshrc
    '';
  };

  # git itself is configured manually via ~/.gitconfig (libsecret), not
  # home-manager's programs.git, so gh's credential helper has nothing to
  # hook into — leave it disabled and rely on GH_TOKEN for `gh` auth only.
  # TODO: THIS WAS DONE BY AI
  programs.gh = {
    enable = true;
    gitCredentialHelper.enable = false;
  };

  programs.libreoffice = {
    enable = true;
    package = pkgs.libreoffice-still;
    settings = {
      "/org.openoffice.Office.Common/Misc" = {
        SymbolSet = 0;
        SymbolStyle = "colibre";
      };
      "/org.openoffice.Office.Common/Appearance" = {
        LibreOfficeTheme = 1;
        ApplicationAppearance = 1;
      };
    };
  };

  programs.starship = {
    enable = true;
    enableZshIntegration = true;

    settings = {
      "$schema" = "https://starship.rs/config-schema.json";
      format = ''
        $directory$git_branch$git_status$python $time
        $character'';
      aws = {
        format = ''\[[$symbol($profile)(\($region\))(\[$duration\])]($style)\]'';
      };
      azure = {
        format = ''\[[$symbol($subscription)]($style)\]'';
      };
      battery = {
        format = ''\[[$symbol$percentage]($style)\]'';
      };
      buf = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      bun = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      c = {
        format = ''\[[$symbol($version(-$name))]($style)\]'';
      };
      cmake = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      cmd_duration = {
        format = ''\[[⏱ $duration]($style)\]'';
        disabled = true;
      };
      cobol = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      conda = {
        format = ''\[[$symbol$environment]($style)\]'';
      };
      container = {
        format = ''\[[$symbol \[$name\]]($style)\]'';
      };
      cpp = {
        format = ''\[[$symbol($version(-$name))]($style)\]'';
      };
      crystal = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      daml = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      dart = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      deno = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      direnv = {
        format = ''\[[$symbol$loaded/$allowed]($style)\]'';
      };
      docker_context = {
        format = ''\[[$symbol$context]($style)\]'';
      };
      dotnet = {
        format = ''\[[$symbol($version)(🎯 $tfm)]($style)\]'';
      };
      elixir = {
        format = ''\[[$symbol($version \(OTP $otp_version\))]($style)\]'';
      };
      elm = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      erlang = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      fennel = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      fortran = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      fossil_branch = {
        format = ''\[[$symbol$branch]($style)\]'';
      };
      fossil_metrics = {
        format = ''\[[+$added]($added_style)\]\[[-$deleted]($deleted_style)\]'';
      };
      gcloud = {
        format = ''\[[$symbol$account(@$domain)(\($region\))]($style)\]'';
      };
      git_branch = {
        format = ''\[[$symbol$branch]($style)\]'';
      };
      git_commit = {
        format = ''\[[\($hash$tag\)]($style)\]'';
      };
      git_metrics = {
        format = ''\[[+$added]($added_style)\]\[[-$deleted]($deleted_style)\]'';
      };
      git_state = {
        format = ''\[[$state ($progress_current/$progress_total)]($style)\]'';
      };
      git_status = {
        format = ''([\[$all_status$ahead_behind\]]($style))'';
      };
      gleam = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      golang = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      gradle = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      guix_shell = {
        format = ''\[[$symbol]($style)\]'';
      };
      haskell = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      haxe = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      helm = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      hg_branch = {
        format = ''\[[$symbol$branch]($style)\]'';
      };
      hostname = {
        format = ''\[[$ssh_symbol($hostname)]($style)\] '';
      };
      java = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      jobs = {
        format = ''\[[$symbol$number]($style)\]'';
      };
      julia = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      kotlin = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      kubernetes = {
        format = ''\[[$symbol$context( \($namespace\))]($style)\]'';
      };
      localip = {
        format = ''\[[$localipv4]($style)\]'';
      };
      lua = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      maven = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      memory_usage = {
        format = ''\[$symbol[$ram( | $swap)]($style)\]'';
      };
      meson = {
        format = ''\[[$symbol$project]($style)\]'';
      };
      mise = {
        format = ''\[[$symbol$health]($style)\]'';
      };
      mojo = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      nats = {
        format = ''\[[$symbol$name]($style)\]'';
      };
      netns = {
        format = ''\[[$symbol \[$name\]]($style)\]'';
      };
      nim = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      nix_shell = {
        format = ''\[[$symbol$state( \($name\))]($style)\]'';
      };
      nodejs = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      ocaml = {
        format = ''\[[$symbol($version)(\($switch_indicator$switch_name\))]($style)\]'';
      };
      odin = {
        format = ''\[[$symbol($version )]($style)\]'';
      };
      opa = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      openstack = {
        format = ''\[[$symbol$cloud(\($project\))]($style)\]'';
      };
      os = {
        format = ''\[[$symbol]($style)\]'';
      };
      package = {
        format = ''\[[$symbol$version]($style)\]'';
      };
      perl = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      php = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      pijul_channel = {
        format = ''\[[$symbol$channel]($style)\]'';
      };
      pixi = {
        format = ''\[[$symbol$version( $environment)]($style)\]'';
      };
      pulumi = {
        format = ''\[[$symbol$stack]($style)\]'';
      };
      purescript = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      python = {
        format = ''\[[($virtualenv)]($style)\]'';
        detect_extensions = [ ];
        detect_files = [ ];
        detect_folders = [ ];
      };
      quarto = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      raku = {
        format = ''\[[$symbol($version-$vm_version)]($style)\]'';
      };
      red = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      rlang = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      ruby = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      rust = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      scala = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      shell = {
        format = ''\[[$indicator]($style)\]'';
      };
      singularity = {
        format = ''\[[$symbol\[$env\]]($style)\]'';
      };
      solidity = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      spack = {
        format = ''\[[$symbol$environment]($style)\]'';
      };
      status = {
        format = ''\[[$symbol$status]($style)\]'';
      };
      sudo = {
        format = ''\[[as $symbol]($style)\]'';
      };
      swift = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      terraform = {
        format = ''\[[$symbol$workspace]($style)\]'';
      };
      time = {
        format = ''\[[$time]($style)\]'';
        time_format = "%H:%M";
        disabled = false;
      };
      typst = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      username = {
        format = ''\[[$user]($style)\]'';
      };
      vagrant = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      vcsh = {
        format = ''\[vcsh [$symbol$repo]($style)\]'';
      };
      vlang = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      xmake = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
      zig = {
        format = ''\[[$symbol($version)]($style)\]'';
      };
    };
  };

  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      "image/jpeg" = "swayimg.desktop";
      "image/png" = "swayimg.desktop";
      "image/gif" = "swayimg.desktop";
      "image/webp" = "swayimg.desktop";
      "image/bmp" = "swayimg.desktop";
      "image/tiff" = "swayimg.desktop";
      "image/svg+xml" = "swayimg.desktop";
      "image/x-icon" = "swayimg.desktop";
      "video/mp4" = "mpv.desktop";
      "video/x-matroska" = "mpv.desktop";
      "video/webm" = "mpv.desktop";
      "video/avi" = "mpv.desktop";
      "video/quicktime" = "mpv.desktop";
      "video/x-msvideo" = "mpv.desktop";
      "video/mpeg" = "mpv.desktop";
      "video/ogg" = "mpv.desktop";
      "video/x-flv" = "mpv.desktop";
      "video/3gpp" = "mpv.desktop";
      "audio/x-opus+ogg" = "mpv.desktop";
      "application/pdf" = "org.pwmt.zathura.desktop";
    };
    associations.removed = {
      "audio/x-opus+ogg" = "org.kde.elisa.desktop";
    };
  };
  xdg.configFile."mimeapps.list".force = true;

  xdg.configFile = {
    "zathura/zathurarc".text = ''
      set selection-clipboard clipboard
      set guioptions shv
    '';

    "swayimg/config".text = ''
      [list]
      all = yes

      [keys.viewer]
      Left = prev_file
      Right = next_file
      d = exec hyprctl dispatch 'hl.dsp.exec_cmd("trash-put \"%\"")'; skip_file
      u = exec bash -c 'echo 0 | trash-restore'
      Period = zoom +10
    '';

    "fastfetch/config.jsonc".text = ''
            {
          "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
          "display": {
              "separator": " "
          },
          "modules": [
              {
                  "type": "host",
                  "key": "╭─󰌢",
                  "keyColor": "green"
              },
              {
                  "type": "cpu",
                  "key": "├─󰻠",
                  "keyColor": "green"
              },
              {
                  "type": "gpu",
                  "key": "├─󰍛",
                  "keyColor": "green"
              },
              {
                  "type": "disk",
                  "key": "├─",
                  "keyColor": "green"
              },
              {
                  "type": "memory",
                  "key": "├─󰑭",
                  "keyColor": "green"
              },
              {
                  "type": "swap",
                  "key": "├─󰓡",
                  "keyColor": "green"
              },
              {
                  "type": "display",
                  "key": "├─󰍹",
                  "keyColor": "green"
              },
              {
                  "type": "brightness",
                  "key": "├─󰃞",
                  "keyColor": "green"
              },
              {
                  "type": "battery",
                  "key": "├─",
                  "keyColor": "green"
              },
              {
                  "type": "poweradapter",
                  "key": "├─",
                  "keyColor": "green"
              },
              {
                  "type": "gamepad",
                  "key": "├─",
                  "keyColor": "green"
              },
              {
                  "type": "bluetooth",
                  "key": "├─",
                  "keyColor": "green"
              },
              {
                  "type": "sound",
                  "key": "╰─",
                  "keyColor": "green"
              },
              "break",

              {
                  "type": "shell",
                  "key": "╭─",
                  "keyColor": "yellow"
              },
              {
                  "type": "terminal",
                  "key": "├─",
                  "keyColor": "yellow"
              },
              {
                  "type": "terminalfont",
                  "key": "├─",
                  "keyColor": "yellow"
              },
              {
                  "type": "lm",
                  "key": "├─󰧨",
                  "keyColor": "yellow"
              },
              {
                  "type": "de",
                  "key": "├─",
                  "keyColor": "yellow"
              },
              {
                  "type": "wm",
                  "key": "├─",
                  "keyColor": "yellow"
              },
              {
                  "type": "theme",
                  "key": "├─󰉼",
                  "keyColor": "yellow"
              },
              {
                  "type": "icons",
                  "key": "├─󰀻",
                  "keyColor": "yellow"
              },
              {
                  "type": "wallpaper",
                  "key": "╰─󰸉",
                  "keyColor": "yellow"
              },
              "break",

              {
                  "type": "title",
                  "key": "╭─",
                  "format": "{user-name}@{host-name}",
                  "keyColor": "blue"
              },
              {
                  "type": "os",
                  "key": "├─{icon}", // Just get your distro's logo off nerdfonts.com
                  "keyColor": "blue"
              },
              {
                  "type": "kernel",
                  "key": "├─",
                  "keyColor": "blue"
              },
              {
                  "type": "packages",
                  "key": "├─󰏖",
                  "keyColor": "blue"
              },
              {
                  "type": "uptime",
                  "key": "├─󰅐",
                  "keyColor": "blue"
              },
              {
                  "type": "media",
                  "key": "├─󰝚",
                  "keyColor": "blue"
              },
              {
                  "type": "localip",
                  "key": "├─󰩟",
                  "compact": true,
                  "keyColor": "blue"
              },
              {
                  "type": "publicip",
                  "key": "├─󰩠",
                  "keyColor": "blue",
                  "timeout": 1000
              },
              {
                  "type": "wifi",
                  "key": "├─",
                  "format": "{ssid}",
                  "keyColor": "blue"
              },
              {
                  "type": "locale",
                  "key": "╰─",
                  "keyColor": "blue"
              }
          ]
      }    '';

    "fuzzel/fuzzel.ini".text = ''
      font=Google Sans Flex:weight=medium
      terminal=kitty -1
      prompt=">>  "
      layer=overlay

      [colors]
      background=131315ff
      text=e4e2e3ff
      selection=474648ff
      selection-text=c8c6c7ff
      border=474648dd
      match=c2c6d6ff
      selection-match=c2c6d6ff

      [border]
      radius=17
      width=1

      [dmenu]
      exit-immediately-if-empty=yes
    '';

    "tmux/tmux.conf".text = ''
      set  -g default-terminal "tmux-256color"
      setw  -g xterm-keys on
      set  -g default-shell   "${pkgs.zsh}/bin/zsh"
      set  -g base-index      0
      setw -g pane-base-index 0

      set -g status-keys vi
      set -g mode-keys vi

      set  -g mouse             on
      set  -g focus-events      off
      setw -g aggressive-resize off
      setw -g clock-mode-style  12
      set  -s escape-time       10
      set  -g history-limit     2000
      set  -g allow-passthrough on

      bind-key -n M-Left select-pane -L
      bind-key -n M-Right select-pane -R
      bind-key -n M-Up select-pane -U
      bind-key -n M-Down select-pane -D

      bind-key -n S-Up copy-mode -e \; send-keys -X -N 1 scroll-up
      bind-key -T copy-mode-vi S-Up send-keys -X -N 1 scroll-up
      bind-key -T copy-mode-vi S-Down send-keys -X -N 1 scroll-down

      bind-key -T prefix Space copy-mode
      bind-key -T copy-mode-vi v send-keys -X begin-selection
      bind-key -T copy-mode-vi + send-keys -X copy-pipe-and-cancel "wl-copy"

      set -g @plugin 'tmux-plugins/tpm'
      set -g @plugin 'tmux-plugins/tmux-resurrect'
      set -g @plugin 'tmux-plugins/tmux-continuum'
      set -g @plugin 'vaaleyard/tmux-dotbar'

      set -g @continuum-restore 'off'
      set -g @continuum-save-interval '10'

      run '~/.tmux/plugins/tpm/tpm'
    '';

    "fontconfig/fonts.conf".text = ''
      <?xml version="1.0"?>
      <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
      <fontconfig>
          <match target="font">
              <edit name="rgba" mode="assign">
              <const>none</const>
          </edit>
        </match>
      </fontconfig>
    '';
  };

  # Auto-symlink everything from ~/dotfiles/.config/ except entries managed
  # by home-manager itself (systemd, mimeapps.list, fontconfig, doublecmd).
  # To add a new app: drop its config into ~/dotfiles/.config/ and rebuild.
  home.file = autoConfigEntries // {
    ".config/rbw/config.json".text = builtins.toJSON {
      email = "takacs.richard121@gmail.com";
      sso_id = null;
      base_url = "https://api.bitwarden.eu";
      identity_url = "https://identity.bitwarden.eu";
      ui_url = "https://vault.bitwarden.eu";
      notifications_url = "https://notifications.bitwarden.eu";
      lock_timeout = 3600;
      sync_interval = 3600;
      pinentry = "pinentry";
      client_cert_path = null;
    };

    ".gitconfig".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.gitconfig";

    ".claude/settings.json".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.claude/settings.json";

    # doublecmd: only track config files, not runtime files (history, tabs, sessions)
    ".config/doublecmd/doublecmd.xml".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.config/doublecmd/doublecmd.xml";
    ".config/doublecmd/shortcuts.scf".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.config/doublecmd/shortcuts.scf";
    ".config/doublecmd/colors.json".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.config/doublecmd/colors.json";
    ".config/doublecmd/highlighters.xml".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.config/doublecmd/highlighters.xml";
    ".config/doublecmd/multiarc.ini".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/.config/doublecmd/multiarc.ini";
  };

}
