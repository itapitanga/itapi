# itapi — Roadmap de Desenvolvimento

## ✅ Fase 1 — MVP

- Janela principal com HeaderBar (botões Open, Save, New Tab) e título dinâmico
- Editor `GtkSource::View`: fonte mono, números de linha, highlight da linha atual, auto-indent, espaços (2), tema Adwaita-dark
- Gerenciamento de arquivo: abrir, salvar, salvar como, novo — com dialogs e confirmação de mudanças
- Detecção automática de linguagem pelo nome do arquivo
- Barra de status: linha, coluna, linguagem, encoding, %
- CSS tema escuro estilo VS Code (`#1e1e1e`)
- Atalhos: `Ctrl+S/O/N/Q/Z/Y/A/C/V/X`
- `ruby bin/itapi`, `ruby bin/itapi arquivo.rb`, `ruby bin/itapi .`
- AppImage: `bash packaging/build-appimage.sh` → binário autocontido de ~36MB

---

## ✅ Fase 2 — Editor completo (inspirado em Neovim · Spacemacs · Zed)

### Tabs
- `Gtk::Notebook` com aba por arquivo
- Rótulo mostra nome + `●` quando há alterações não salvas
- `Ctrl+T` novo, `Ctrl+W` fecha, `Ctrl+Tab` / `Ctrl+Shift+Tab` navega, botão `+`
- Ao fechar a última aba abre uma nova em branco
- Confirmação de save ao fechar aba com alterações

### Find bar (`Ctrl+F`)
- Busca incremental com highlight em todo o buffer via `GtkSource::SearchContext`
- `Enter` → próxima, `Shift+Enter` → anterior, `Esc` → fecha
- Replace / Replace All
- Toggle case-sensitive
- Contador de resultados ("N matches")
- Campo fica vermelho quando não há resultado

### Command Palette (`Ctrl+Shift+P`)
- Modal com lista de todos os comandos disponíveis
- Busca fuzzy por subsequência com scoring (bônus para caracteres consecutivos)
- Navegação por setas, `Enter` executa, `Esc` cancela
- Mostra atalho de cada comando

### File Finder (`Ctrl+P`)
- Fuzzy search em todos os arquivos do projeto
- Detecta raiz do projeto pelo marcador `.git`
- Ignora `.git`, `node_modules`, `vendor`, `.bundle`, `packaging/AppDir`
- Scoring com bônus para match no nome do arquivo e início de componente de path
- Exibe nome do arquivo + diretório separados

### Recent Files
- Persiste os últimos 20 arquivos abertos em `~/.config/itapi/recent_files.json`
- Escrita atômica (`.tmp` → rename) para evitar corrupção
- Populado automaticamente em todo open/save

---

## 🔲 Fase 3 — Árvore de arquivos + polish

- **Sidebar com árvore de arquivos** (`Gtk::TreeView` ou `Gtk::ListBox` hierárquico)
  - Toggle com `Ctrl+B`
  - Clique abre arquivo em nova aba
  - Hover mostra caminho completo
  - Ícones por tipo de arquivo (Nerd Fonts ou emoji fallback)
- **Minimap** (scroll preview à direita, estilo VS Code)
- **Breadcrumbs** na HeaderBar: `projeto / src / arquivo.rb` clicável (inspirado no Zed)
- **Status bar clicável**: clicar na linguagem abre seletor de syntax highlight
- **Zoom de fonte**: `Ctrl++` / `Ctrl+-` / `Ctrl+0`
- **Wrap de linha** toggle (`Alt+Z`)
- **Múltiplas janelas**: `Ctrl+Shift+N` abre nova janela independente

---

## 🔲 Fase 4 — Git + terminal

- **Git status no gutter**: indicadores `+` (adicionado), `~` (modificado), `-` (removido) por linha
  - Usa `git diff` via subprocess, reprocessa ao salvar
  - Inspirado no indicador de diff do Neovim
- **Terminal integrado** (`Ctrl+\``)
  - Painel inferior com `Vte::Terminal` (gem `vte3`)
  - Toggle show/hide, preserva sessão entre toggles
  - Shell padrão do sistema
- **Git blame inline**: ao posicionar cursor, mostra autor + data na status bar
- **Diff viewer**: abrir dois arquivos lado a lado com highlight de diferenças

---

## 🔲 Fase 5 — LSP + autocomplete

- **Language Server Protocol** via subprocess + JSON-RPC
  - Gerenciador de servidores: `ruby-lsp`, `solargraph`, `clangd`, `pylsp`, `typescript-language-server`
  - Auto-detecção pelo tipo de arquivo
- **Autocomplete** (`Ctrl+Space`)
  - Popup com `Gtk::Popover` + lista de sugestões
  - Snippet expansion com `Tab`
  - Documentação inline no popup (hover docs)
- **Go to definition** (`F12` / `Ctrl+Click`)
- **Find references** (`Shift+F12`)
- **Inline diagnostics**: sublinhado de erros/warnings + ícones no gutter
- **Hover information**: tooltip com tipo/doc ao pausar sobre símbolo

---

## 🔲 Fase 6 — Split view + workspaces

- **Split vertical** (`Ctrl+\`) e **horizontal** (`Ctrl+Shift+\`)
  - Até 4 painéis simultâneos
  - Arrastar abas entre painéis
  - Fechar painel com `Ctrl+W` quando há mais de um
- **Workspaces** (inspirado no Spacemacs layouts)
  - Salvar/restaurar layout de painéis por projeto
  - Persistido em `~/.config/itapi/workspaces.json`
- **Buscar no projeto** (`Ctrl+Shift+F`)
  - Ripgrep ou grep como backend
  - Resultados em painel lateral com clique para navegar
  - Replace no projeto com preview e confirmação

---

## 🔲 Fase 7 — Distribuição

- **Flathub**: manifest `io.github.itapitanga.itapi.yml`, CI para build automático
- **Pacote .deb**: `dpkg-buildpackage`, publicar no GitHub Releases
- **Pacote .rpm**: para Fedora/RHEL
- **macOS**: `.app` bundle via `platypus` + DMG
- **Windows**: `.exe` via OCRA + runtime GTK MSYS2 (complexo, baixa prioridade)
- **Auto-update**: verificar nova versão no GitHub Releases ao iniciar (opt-in)

---

## Atalhos de referência (estado atual)

| Atalho | Ação |
|---|---|
| `Ctrl+T` | Nova aba |
| `Ctrl+W` | Fechar aba |
| `Ctrl+Tab` | Próxima aba |
| `Ctrl+Shift+Tab` | Aba anterior |
| `Ctrl+N` | Nova aba |
| `Ctrl+O` | Abrir arquivo |
| `Ctrl+S` | Salvar |
| `Ctrl+Shift+S` | Salvar como |
| `Ctrl+F` | Abrir/fechar find bar |
| `Ctrl+P` | File finder |
| `Ctrl+Shift+P` | Command palette |
| `Ctrl+Z` | Desfazer |
| `Ctrl+Shift+Z` / `Ctrl+Y` | Refazer |
| `Ctrl+A` | Selecionar tudo |
| `Ctrl+Q` / `Alt+F4` | Sair |
