#!/usr/bin/env bash

set -e

DOTFILES_REPO="https://github.com/tahiry-dev-29/dotfiles.git"
DOTFILES_DIR="$HOME/dotfiles"
CONFIG_DIR="$HOME/.config"
CURRENT_DATE="$(date +%Y%m%d_%H%M%S)"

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
read -p "  [?] Do you want to auto-install required system tools (tree, ripgrep, fd, zoxide, btop, bun, pnpm, gh)? [Y/n] " ans_deps
if [[ "$ans_deps" =~ ^([yY][eE][sS]|[yY]|"")$ ]]; then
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
read -p "  [?] Do you want to auto-install MesloLGS NF (Nerd Font for Icons)? [Y/n] " ans_font
if [[ "$ans_font" =~ ^([yY][eE][sS]|[yY]|"")$ ]]; then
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

for app in "${apps[@]}"; do
    read -p "  [?] Install $app ? [Y/n] " response
    if [[ "$response" =~ ^([nN][oO]|[nN])$ ]]; then
        wants[$app]=false
        echo "      ⏭️  Skipping $app."
    else
        wants[$app]=true
    fi
done

echo "-----------------------------------------------"

# 3.5. Git-crypt setup for encrypted secrets
echo ""
echo "🔐 Git-crypt — chiffrement des secrets"
if command -v git-crypt &> /dev/null; then
    # Vérifier si git-crypt est déjà initialisé dans ce dépôt
    if git-crypt -C "$DOTFILES_DIR" status &>/dev/null; then
        echo "  🔓 git-crypt déjà initialisé. Déverrouillage (entrez votre mot de passe secret)..."
        git-crypt -C "$DOTFILES_DIR" unlock || echo "  ⚠️  Échec du déverrouillage. Vérifiez votre mot de passe."
    elif [ -d "$DOTFILES_DIR/.git" ]; then
        read -p "  [?] Initialiser git-crypt avec un nouveau mot de passe secret ? [Y/n] " ans_gitcrypt
        if [[ ! "$ans_gitcrypt" =~ ^([nN][oO]|[nN])$ ]]; then
            read -s -p "  Entrez le mot de passe secret pour git-crypt: " GITCRYPT_PASS
            echo ""
            echo "$GITCRYPT_PASS" | git-crypt -C "$DOTFILES_DIR" init -
            echo "  ✅ git-crypt initialisé. Les fichiers *.secret et secrets/ sont maintenant chiffrés."
        fi
    fi
else
    echo "  ⚠️  git-crypt non installé. Les secrets *.secret ne seront pas déchiffrés."
fi

echo "🚀 Applying configurations..."

mkdir -p "$CONFIG_DIR"

# Standard Apps (non-secret)
for app in "nvim" "trunk" "lazygit" "lazydocker" "fish" "ghostty" "eslint"; do
    if [ "${wants[$app]}" = true ] && [ -d "$DOTFILES_DIR/stow/$app" ]; then
        stow_app "$app" "$HOME"
    fi
done

# Apps with optional encrypted secrets (codex, claude, orca, antigravity, gh, brave)
# On exclut les fichiers *.secret du stow (ils sont gérés séparément après git-crypt)
for app in "codex" "claude" "orca" "antigravity" "gh" "brave"; do
    if [ "${wants[$app]}" = true ] && [ -d "$DOTFILES_DIR/stow/$app" ]; then
        echo ""
        echo "🔐 Setting up $app (avec secrets chiffrés)..."
        # Stow en ignorant les fichiers .secret
        stow -t "$HOME" -d "$DOTFILES_DIR/stow" --ignore='\.secret$' "$app" || {
            echo "⚠️  Stow a rencontré des conflits pour $app. Résolvez-les et relancez, ou utilisez stow --adopt."
        }

        # Copier les secrets déchiffrés depuis le dépôt vers l'emplacement cible
        _secret_files=$(find "$DOTFILES_DIR/stow/$app" -name "*.secret" -type f 2>/dev/null || true)
        if [ -n "$_secret_files" ]; then
            echo "  🔓 Installation des secrets pour $app (git-crypt doit être déverrouillé)..."
            while IFS= read -r _sf; do
                _target="$HOME/${_sf#$DOTFILES_DIR/stow/$app/}"
                _target="${_target%.secret}"
                mkdir -p "$(dirname "$_target")"
                if [ -e "$_target" ] && [ ! -L "$_target" ]; then
                    cp -a "$_target" "${_target}.bak.${CURRENT_DATE}"
                    echo "  📦 Sauvegardé $_target -> ${_target}.bak.${CURRENT_DATE}"
                fi
                if [ -f "$_sf" ]; then
                    cp "$_sf" "$_target"
                    chmod 600 "$_target"
                    echo "  ✅ Secret installé: $_target"
                else
                    echo "  ⚠️  Fichier secret non déchiffré (git-crypt verrouillé): $_sf"
                fi
            done <<< "$_secret_files"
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
    read -p "  [?] Do you want to auto-clone required Zsh plugins? [Y/n] " ans_zsh_plugins
    if [[ "$ans_zsh_plugins" =~ ^([yY][eE][sS]|[yY]|"")$ ]]; then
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
    read -p "  [?] Do you want to enable the Angular & Nx Aliases? [y/N] " ans_angular
    if [[ "$ans_angular" =~ ^([yY][eE][sS]|[yY])$ ]]; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.angular_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.angular_aliases.zsh" "$HOME/.angular_aliases.zsh"
    fi

    read -p "  [?] Do you want to enable the Docker Aliases? [y/N] " ans_docker
    if [[ "$ans_docker" =~ ^([yY][eE][sS]|[yY])$ ]]; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.docker_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.docker_aliases.zsh" "$HOME/.docker_aliases.zsh"
    fi

    read -p "  [?] Do you want to enable the Flutter Aliases? [y/N] " ans_flutter
    if [[ "$ans_flutter" =~ ^([yY][eE][sS]|[yY])$ ]]; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.flutter_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.flutter_aliases.zsh" "$HOME/.flutter_aliases.zsh"
    fi

    read -p "  [?] Do you want to enable the NestJS & Prisma Aliases? [y/N] " ans_nestjs
    if [[ "$ans_nestjs" =~ ^([yY][eE][sS]|[yY])$ ]]; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.nestjs_prisma_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.nestjs_prisma_aliases.zsh" "$HOME/.nestjs_prisma_aliases.zsh"
    fi

    read -p "  [?] Do you want to enable the Git & GitHub CLI Aliases? [y/N] " ans_git
    if [[ "$ans_git" =~ ^([yY][eE][sS]|[yY])$ ]]; then
        [ -f "$DOTFILES_DIR/stow/zsh-optional/.git_aliases.zsh" ] && ln -sf "$DOTFILES_DIR/stow/zsh-optional/.git_aliases.zsh" "$HOME/.git_aliases.zsh"
    fi
fi

# 5. Skills Migration Tool (migrate_skills.py)
echo ""
echo "🤖 Skills Migration Tool (skill-list / skill-migrate / skill-sync)"
read -p "  [?] Install migrate_skills.py to ~/.local/share/thr-skill/scripts/ (stable location)? [Y/n] " ans_skill
if [[ "$ans_skill" =~ ^([yY][eE][sS]|[yY]|"")$ ]]; then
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
