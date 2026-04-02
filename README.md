# itapi

A lightweight, fast desktop text editor built with Ruby and GTK3.  
Inspired by the visual design of Cursor/Zed with VS Code-style keyboard shortcuts.

## Option A — AppImage (recommended, no Ruby required)

Download the latest `.AppImage` from the [Releases](https://github.com/itapitanga/itapi/releases) page.

**Runtime dependencies** (usually already installed on any GNOME/GTK desktop):

```bash
# Ubuntu / Debian
sudo apt install libgtk-3-0 libgtksourceview-3.0-0

# Fedora / RHEL
sudo dnf install gtk3 gtksourceview3

# Arch Linux
sudo pacman -S gtk3 gtksourceview3
```

Then run:

```bash
chmod +x itapi-*-x86_64.AppImage
./itapi-*-x86_64.AppImage
./itapi-*-x86_64.AppImage path/to/file.rb
```

---

## Option B — From source (requires Ruby)

### System dependencies

**Ubuntu / Debian**
```bash
sudo apt install libgtk-3-dev libgtksourceview-3.0-dev ruby-dev
```

**Fedora / RHEL**
```bash
sudo dnf install gtk3-devel gtksourceview3-devel ruby-devel
```

**Arch Linux**
```bash
sudo pacman -S gtk3 gtksourceview3 ruby
```

**macOS (Homebrew)**
```bash
brew install gtk+3 gtksourceview3 pkg-config
```

### Install and run

```bash
git clone https://github.com/itapitanga/itapi
cd itapi
gem install bundler
bundle install
ruby bin/itapi
ruby bin/itapi path/to/file.rb
```

---

## Building the AppImage yourself

```bash
sudo apt install librsvg2-bin wget squashfs-tools
bash packaging/build-appimage.sh
```

Produces `itapi-VERSION-x86_64.AppImage` in the project root.

## Keyboard shortcuts

| Shortcut           | Action                        |
|--------------------|-------------------------------|
| `Ctrl+N`           | New file                      |
| `Ctrl+O`           | Open file                     |
| `Ctrl+S`           | Save                          |
| `Ctrl+Shift+S`     | Save as                       |
| `Ctrl+Z`           | Undo                          |
| `Ctrl+Shift+Z`     | Redo                          |
| `Ctrl+Y`           | Redo (alternative)            |
| `Ctrl+A`           | Select all                    |
| `Ctrl+C`           | Copy                          |
| `Ctrl+V`           | Paste                         |
| `Ctrl+X`           | Cut                           |
| `Ctrl+F`           | Find *(coming soon)*          |
| `Ctrl+Q` / `Alt+F4`| Quit                          |

## Features (Phase 1)

- Dark theme (VS Code Dark aesthetic — `#1e1e1e` background)
- Syntax highlighting via GtkSourceView for 150+ languages
- Automatic language detection from file extension
- Line numbers and current-line highlight
- Auto-indent with spaces (2-space indent)
- Undo/redo history
- Status bar: line, column, language, encoding
- Prompts to save on close / new-file when there are unsaved changes

## Roadmap

- [ ] Multiple tabs
- [ ] Find & Replace
- [ ] File tree sidebar
- [ ] LSP / autocomplete
- [ ] Integrated terminal
- [ ] Split view
