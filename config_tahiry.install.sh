#!/usr/bin/env bash

set -e

DOTFILES_REPO="https://github.com/tahiry-dev-29/dotfiles.git"
DOTFILES_DIR="$HOME/dotfiles"
CONFIG_DIR="$HOME/.config"
CURRENT_DATE="$(date +%Y%m%d_%H%M%S)"

# --- Interactive selection functions (Space = check/uncheck) ---

# ask_yes_no : simple prompt where Space = Yes, n/N = No
ask_yes_no() {
    local prompt="$1"
    local key
    echo -n "  [?] $prompt [space=Yes / n=No] "
    read -s -n 1 key
    echo ""
    if [ "$key" = "n" ] || [ "$key" = "N" ]; then
        echo "  ⏭️  No."
        return 1
    else
        echo "  ✅ Yes."
        return 0
    fi
}

# select_apps : checkbox menu navigable with arrows, Space to toggle
# Usage: select_apps apps_array_name wants_array_name
select_apps() {
    local -n _apps=$1
    local -n _wants=$2
    local count=${#_apps[@]}
    local selected=0
    local i key key2 key3 app

    # Initialize all to true by default
    for ((i=0; i<count; i++)); do
        _wants[${_apps[$i]}]=true
    done

    while true; do
        # Remonter le curseur pour redessiner le menu en place
        echo -e "\033[${count}L" 2>/dev/null || true
        tput cuu1 2>/dev/null || true

        echo ""
        echo "==============================================="
        echo "📋  Select applications to install"
        echo "   Up/Down arrows: navigate   Space: toggle   Enter: validate"
        echo "==============================================="
        echo ""

        for ((i=0; i<count; i++)); do
            app="${_apps[$i]}"
            if [ "${_wants[$app]}" = true ]; then
                checked="[X]"
            else
                checked="[ ]"
            fi
            if [ "$i" -eq "$selected" ]; then
                echo "  ▶ $checked $app"
            else
                echo "    $checked $app"
            fi
        done

        echo ""
        read -s -n 1 key

        case "$key" in
            $'\x1b')
                # Arrow key sequence (ESC [ A/B)
                read -s -n 1 key2
                read -s -n 1 key3
                if [ "$key2" = "[" ]; then
                    case "$key3" in
                        "A")  # Haut
                            selected=$((selected - 1))
                            if [ "$selected" -lt 0 ]; then selected=$((count - 1)); fi
                            ;;
                        "B")  # Bas
                            selected=$((selected + 1))
                            if [ "$selected" -ge "$count" ]; then selected=0; fi
                            ;;
                    esac
                fi
                ;;
            " ")
                # Space: toggle selected application
                app="${_apps[$selected]}"
                if [ "${_wants[$app]}" = true ]; then
                    _wants[$app]=false
                else
                    _wants[$app]=true
                fi
                ;;
            "")
                # Enter: confirm
                break
                ;;
        esac
    done

    echo ""
    echo "✅ Selection complete."
}

echo "==============================================="
echo "🚀 Tahiry's Dotfiles Bootstrap Installer"
echo "==============================================="

# 1. Auto-Clone
if [ -d "$DOTFILES_DIR" ]; then
    echo "✅ Dotfiles repository already exists at $DOTFILES_DIR. Pulling latest..."
    cd "$DOTFILES_DIR"
    git pull origin master
else
    echo "📦 Cloning dotfiles repository to $DOTFILES_DIR..."
    git clone "$DOTFILES_REPO" "$DOTFILES_DIR"
    cd "$DOTFILES_DIR"
fi

# 2. Install Dependencies
echo ""
echo "📦 System Dependencies"
if ask_yes_no "Auto-install required system tools (tree, ripgrep, fd, zoxide, btop, bun, pnpm, gh) ?"; then
    echo "  🔄 Detecting OS and installing packages..."
    if command -v apt-get &> /dev/null; then
        sudo apt-get update
        sudo apt-get install -y tree ripgrep zoxide fd-find psmisc curl wget unzip git-crypt stow btop
        
        # GitHub CLI for APT
        if ! command -v gh &> /dev/null; then
            echo "  🐙 Installing GitHub CLI..."
            curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg
            sudo chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg
            echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
            sudo apt-get update
            sudo apt-get install -y gh
        fi
    elif command -v brew &> /dev/null; then
        brew install tree ripgrep zoxide fd psmisc curl wget unzip gh git-crypt stow btop
    elif command -v pacman &> /dev/null; then
        sudo pacman -Sy --noconfirm tree ripgrep zoxide fd psmisc curl wget unzip github-cli git-crypt stow btop
    else
        echo "  ⚠️ Unsupported package manager. Please install tree, ripgrep, fd, zoxide, btop, and stow manually."
    fi

    # Install Bun
    if ! command -v bun &> /dev/null; then
        echo "  🍞 Installing Bun..."
        curl -fsSL https://bun.sh/install | bash
    fi

    # Install pnpm
    if ! command -v pnpm &> /dev/null; then
        echo "  📦 Installing pnpm..."
        curl -fsSL https://get.pnpm.io/install.sh | sh -
    fi

    # Install NVM dynamically (latest release) and Node.js LTS
    if [ ! -d "$HOME/.nvm" ]; then
        echo "  🟢 Installing NVM (Node Version Manager) & Node.js LTS..."
        NVM_LATEST=$(curl -s https://api.github.com/repos/nvm-sh/nvm/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
        if [ -z "$NVM_LATEST" ]; then NVM_LATEST="v0.40.1"; fi # fallback
        curl -o- "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_LATEST}/install.sh" | bash
        
        # Load NVM and install Node.js LTS
        export NVM_DIR="$HOME/.nvm"
        [ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"
        nvm install --lts
        nvm use --lts
        nvm alias default 'lts/*'
    else
        echo "  ✅ NVM is already installed."
    fi

    # Install Herdr (terminal workspace manager for AI coding agents)
    if ! command -v herdr &> /dev/null; then
        echo "  🦬 Installing Herdr..."
        curl -fsSL https://herdr.dev/install.sh | sh
    else
        echo "  ✅ Herdr is already installed."
    fi
    echo "  ✅ Dependencies installed!"
fi

# 3. Visuals & Fonts
echo ""
echo "🎨 Visuals & Fonts"
if ask_yes_no "Auto-install MesloLGS NF (Nerd Font for icons) ?"; then
    echo "  📥 Downloading MesloLGS NF..."
    if [[ "$OSTYPE" == "darwin"* ]]; then
        FONT_DIR="$HOME/Library/Fonts"
    else
        FONT_DIR="$HOME/.local/share/fonts"
    fi
    mkdir -p "$FONT_DIR"
    wget -qO "$FONT_DIR/MesloLGS NF Regular.ttf" "https://github.com/romkatv/powerlevel10k-media/raw/master/MesloLGS%20NF%20Regular.ttf"
    wget -qO "$FONT_DIR/MesloLGS NF Bold.ttf" "https://github.com/romkatv/powerlevel10k-media/raw/master/MesloLGS%20NF%20Bold.ttf"
    wget -qO "$FONT_DIR/MesloLGS NF Italic.ttf" "https://github.com/romkatv/powerlevel10k-media/raw/master/MesloLGS%20NF%20Italic.ttf"
    wget -qO "$FONT_DIR/MesloLGS NF Bold Italic.ttf" "https://github.com/romkatv/powerlevel10k-media/raw/master/MesloLGS%20NF%20Bold%20Italic.ttf"
    if command -v fc-cache &> /dev/null; then
        fc-cache -f "$FONT_DIR"
    fi
    echo "  ✅ Fonts installed successfully!"
fi

# Function to stow applications
stow_app() {
    local app=$1
    local target=$2
    
    echo "🔗 Stowing: $app"
    stow -t "$target" -d "$DOTFILES_DIR/stow" "$app" || {
        echo "⚠️  Stow encountered conflicts for $app. Please resolve them and re-run, or use stow --adopt."
    }
}

# 4. Interactive Menu
echo ""
echo "-----------------------------------------------"

declare -A wants
apps=("nvim" "trunk" "lazygit" "lazydocker" "zsh" "fish" "ghostty" "eslint" "herdr" "codex" "claude" "orca" "antigravity" "gh" "brave")

select_apps apps wants

echo "-----------------------------------------------"

# 3.5. Git-crypt setup for encrypted secrets
echo ""
echo "🔐 Git-crypt — secret encryption"
if command -v git-crypt &> /dev/null; then
    # Check if git-crypt is already initialized in this repository
    if git-crypt -C "$DOTFILES_DIR" status &>/dev/null; then
        echo "  🔓 git-crypt already initialized. Unlocking (enter your secret password)..."
        git-crypt -C "$DOTFILES_DIR" unlock || echo "  ⚠️  Unlock failed. Check your password."
    elif [ -d "$DOTFILES_DIR/.git" ]; then
        if ask_yes_no "Initialize git-crypt with a new secret password ?"; then
            read -s -p "  Entrez le mot de passe secret pour git-crypt: " GITCRYPT_PASS
            echo ""
            echo "$GITCRYPT_PASS" | git-crypt -C "$DOTFILES_DIR" init -
            echo "  ✅ git-crypt initialized. *.secret files and secrets/ are now encrypted."
        fi
    fi
else
    echo "  ⚠️  git-crypt not installed. *.secret files will not be decrypted."
fi

echo "🚀 Applying configurations..."

mkdir -p "$CONFIG_DIR"

# Standard Apps (non-secret)
for app in "nvim" "trunk" "lazygit" "lazydocker" "fish" "ghostty" "eslint"; do
    if [ "${wants[$app]}" = true ] && [ -d "$DOTFILES_DIR/stow/$app" ]; then
        stow_app "$app" "$HOME"
    fi
done

# Apps with optional local secrets (codex, claude, orca, antigravity, gh, brave)
# Secret files (*.secret) are NOT stored in this repository for security.
# They must be provided locally by the user.
for app in "codex" "claude" "orca" "antigravity" "gh" "brave"; do
    if [ "${wants[$app]}" = true ] && [ -d "$DOTFILES_DIR/stow/$app" ]; then
        echo ""
        echo "🔐 Setting up $app (local secrets only)..."

        # Stow non-secret config files only
        stow -t "$HOME" -d "$DOTFILES_DIR/stow" --ignore='\.secret$' "$app" || {
            echo "⚠️  Stow encountered conflicts for $app. Resolve them and re-run, or use stow --adopt."
        }

        # Check for existing local secret files and back them up
        _secret_targets=$(find "$DOTFILES_DIR/stow/$app" -name "*.secret" -type f 2>/dev/null || true)
        if [ -n "$_secret_targets" ]; then
            echo "  🔒 Secret templates found for $app (not committed to repo for security):"
            while IFS= read -r _st; do
                _target="$HOME/${_st#$DOTFILES_DIR/stow/$app/}"
                _target="${_target%.secret}"
                mkdir -p "$(dirname "$_target")"
                if [ -e "$_target" ] && [ ! -L "$_target" ]; then
                    cp -a "$_target" "${_target}.bak.${CURRENT_DATE}"
                    echo "  📦 Backed up existing $_target -> ${_target}.bak.${CURRENT_DATE}"
                fi
                echo "  ⚠️  Please manually place your secret at: $_target (chmod 600 recommended)"
            done <<< "$_secret_targets"
        else
            echo "  ✅ No secret templates for $app."
        fi
    fi
done


# HERDR Specific Logic (back up a live config first so `stow` won't conflict)
if [ "${wants[herdr]}" = true ] && [ -d "$DOTFILES_DIR/stow/herdr" ]; then
    echo ""
    echo "🦬 Setting up Herdr (terminal workspace manager for AI coding agents)..."
    # A running Herdr creates real config files. Stow refuses to overwrite a
    # non-symlink, so back up any existing config before linking the tracked one.
    for _f in "$HOME/.config/herdr/config.toml" "$HOME/.config/herdr/bin/command-palette.sh"; do
        if [ -e "$_f" ] && [ ! -L "$_f" ]; then
            _bak="${_f}.bak.${CURRENT_DATE}"
            mkdir -p "$(dirname "$_bak")"
            cp -a "$_f" "$_bak"
            echo "  📦 Backed up existing $_f -> $_bak"
        fi
    done
    stow_app "herdr" "$HOME"
fi


# ZSH Specific Logic
if [ "${wants[zsh]}" = true ]; then
    echo ""
    echo "🐚 Setting up Zsh core configurations..."
    
    # Clone ZSH Plugins
    echo ""
    echo "⚡ Setting up Zsh Plugins (Prezto, Autosuggestions, Syntax Highlighting)..."
    if ask_yes_no "Auto-clone required Zsh plugins ?"; then
        update_or_clone() {
            local dir=$1
            local repo=$2
            if [ -d "$dir" ]; then
                echo "  🔄 Updating $(basename "$dir")..."
                git -C "$dir" pull origin master >/dev/null 2>&1 || git -C "$dir" pull origin main >/dev/null 2>&1 || true
            else
                echo "  📥 Cloning $(basename "$dir")..."
                git clone --recursive "$repo" "$dir" >/dev/null 2>&1
            fi
        }

        update_or_clone "$HOME/.zprezto" "https://github.com/sorin-ionescu/prezto.git"
        mkdir -p "$HOME/.zsh"
        update_or_clone "$HOME/.zsh/zsh-autosuggestions" "https://github.com/zsh-users/zsh-autosuggestions"
        update_or_clone "$HOME/.zsh/zsh-syntax-highlighting" "https://github.com/zsh-users/zsh-syntax-highlighting.git"
        
        if [ -d "$HOME/.zsh/powerlevel10k" ]; then
            echo "  🔄 Updating powerlevel10k..."
            git -C "$HOME/.zsh/powerlevel10k" pull origin master >/dev/null 2>&1 || true
        else
            echo "  📥 Cloning powerlevel10k..."
            git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$HOME/.zsh/powerlevel10k" >/dev/null 2>&1
        fi
        
        echo "  ✅ Zsh plugins installed/updated successfully!"
    fi

    [ -d "$DOTFILES_DIR/stow/zsh" ] && stow_app "zsh" "$HOME"

    echo ""
    echo "🧩 ZSH Optional Modules"
    if ask_yes_no "Enable Angular & Nx aliases ?"; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.angular_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.angular_aliases.zsh" "$HOME/.angular_aliases.zsh"
    fi

    if ask_yes_no "Enable Docker aliases ?"; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.docker_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.docker_aliases.zsh" "$HOME/.docker_aliases.zsh"
    fi

    if ask_yes_no "Enable Flutter aliases ?"; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.flutter_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.flutter_aliases.zsh" "$HOME/.flutter_aliases.zsh"
    fi

    if ask_yes_no "Enable NestJS & Prisma aliases ?"; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.nestjs_prisma_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.nestjs_prisma_aliases.zsh" "$HOME/.nestjs_prisma_aliases.zsh"
    fi

    if ask_yes_no "Enable Git & GitHub CLI aliases ?"; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.git_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.git_aliases.zsh" "$HOME/.git_aliases.zsh"
    fi
fi

# 5. Skills Migration Tool (migrate_skills.py)
echo ""
echo "🤖 Skills Migration Tool (skill-list / skill-migrate / skill-sync)"
if ask_yes_no "Install migrate_skills.py in ~/.local/share/thr-skill/scripts/ ?"; then
    mkdir -p "$HOME/.local/share/thr-skill/scripts"
    SKILL_SCRIPT_SRC=""
    for _candidate in \
        "$HOME/Downloads/thr-skill/scripts/migrate_skills.py" \
        "$DOTFILES_DIR/scripts/migrate_skills.py"; do
        if [[ -f "$_candidate" ]]; then
            SKILL_SCRIPT_SRC="$_candidate"
            break
        fi
    done
    if [[ -n "$SKILL_SCRIPT_SRC" ]]; then
        cp "$SKILL_SCRIPT_SRC" "$HOME/.local/share/thr-skill/scripts/migrate_skills.py"
        chmod +x "$HOME/.local/share/thr-skill/scripts/migrate_skills.py"
        echo "  ✅ migrate_skills.py installed to ~/.local/share/thr-skill/scripts/"
        echo "  💡 To override: export THR_SKILL_SCRIPT=/custom/path/migrate_skills.py in ~/.zsh_local"
    else
        echo "  ⚠️  migrate_skills.py not found in ~/Downloads/thr-skill/scripts/ or $DOTFILES_DIR/scripts/"
        echo "  💡 You can manually run: cp /path/to/migrate_skills.py ~/.local/share/thr-skill/scripts/"
        echo "  💡 Or set: export THR_SKILL_SCRIPT=/path/to/migrate_skills.py in ~/.zsh_local"
    fi
fi

echo "==============================================="
echo "🎉 Installation complete!"
echo "If any configurations were replaced, they were safely backed up with the .bak extension."
