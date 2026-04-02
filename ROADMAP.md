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

## ✅ Fase 3 — Árvore de arquivos + polish

- **Sidebar com árvore de arquivos** (`Gtk::TreeView` lazy-load)
  - Toggle com `Ctrl+B`
  - Clique abre arquivo em nova aba
  - Hover mostra caminho completo
  - Ícones por tipo de arquivo (emoji fallback)
- **Minimap** (`GtkSource::Map` à direita, estilo VS Code)
- **Breadcrumbs** na HeaderBar: `projeto / src / arquivo.rb` (detecta raiz pelo `.git`)
- **Status bar clicável**: clicar na linguagem abre seletor de syntax highlight
- **Zoom de fonte**: `Ctrl+=` / `Ctrl+-` / `Ctrl+0`
- **Wrap de linha** toggle (`Alt+Z`)
- **Múltiplas janelas**: `Ctrl+Shift+N` abre nova janela independente

---

## ✅ Fase 4 — Git + terminal

- **Git status no gutter**: indicadores `+` (adicionado), `~` (modificado), `-` (removido) por linha
  - `lib/itapi/git_gutter.rb`: usa `git diff --unified=0`, `GtkSource::MarkAttributes`, atualiza ao salvar e ao trocar de aba
- **Terminal integrado** (`Ctrl+grave`)
  - `lib/itapi/terminal_panel.rb`: painel inferior com `Vte::Terminal`
  - Fallback gracioso (label informativo) se a gem `vte3` não estiver instalada
  - Toggle show/hide, preserva sessão, altura padrão 220px
- **Git blame inline**: ao mover o cursor, mostra "autor · data" na status bar
  - `lib/itapi/git_blame.rb`: debounce 800ms, execução em thread background

---

## ✅ Fase 5 — LSP + autocomplete (básico)

- **LspClient** (`lib/itapi/lsp_client.rb`): JSON-RPC 2.0, subprocess via `Open3.popen3`
  - Thread de leitura com `GLib::Idle.add` para callbacks no main loop GTK
  - Suporta: `initialize`, `textDocument/didOpen`, `didChange`, `didSave`, `completion`, `publishDiagnostics`
  - Servidores: `ruby-lsp`, `pylsp`, `clangd`, `typescript-language-server`, `gopls`, `rust-analyzer`
  - `LspManager`: instância compartilhada por linguagem
- **Diagnósticos** (`lib/itapi/diagnostics.rb`): sublinhado vermelho/amarelo nas linhas com erros/warnings via tags GTK
- **Autocomplete** (`Ctrl+Space`): `lib/itapi/autocomplete.rb`
  - `Gtk::Popover` + `Gtk::ListBox` posicionado abaixo do cursor
  - Completar com Enter/Tab, fechar com Esc
- **Go to Definition** (`F12`): `textDocument/definition` → abre arquivo na linha
- **Find References** (`Shift+F12`): `textDocument/references` → modal com lista de ocorrências
- **Hover Docs**: `textDocument/hover` → popover acima do cursor, auto-dismiss em 6s

---

## ✅ Fase 6 — Buscar no projeto

- **ProjectSearch** (`lib/itapi/project_search.rb`): modal `Ctrl+Shift+F`
  - Backend: `rg --vimgrep` se disponível, senão `grep -rn`
  - Detecta raiz pelo `.git`, mostra filename + dir + linha de contexto
  - Click/Enter abre arquivo na linha correta via `window.open_file_at_line`
- **Split view** — ignorado (complexidade excessiva)
- **Workspaces** — ignorado (depende de split view)

---

## ✅ Fase 7 — Distribuição

- **Flathub manifest** (`packaging/io.github.itapitanga.itapi.yml`): runtime GNOME 46, GTK3/GtkSourceView3, filesystem home
- **Pacote .deb** (`packaging/build-deb.sh`): cria estrutura debian/, gera .deb via `dpkg-deb`
  - Dependências: libgtk-3-0, libgtksourceview-3.0-1, ruby, ruby-gtk3
- **Pacote .rpm** (`packaging/build-rpm.sh`): spec file completo para Fedora/RHEL via `rpmbuild`
- **macOS / Windows** — não implementado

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
| `Ctrl+B` | Toggle sidebar |
| `Ctrl+=` / `Ctrl+-` | Zoom in / out |
| `Ctrl+0` | Reset zoom |
| `Alt+Z` | Toggle word wrap |
| `Ctrl+Shift+N` | Nova janela |
| `Ctrl+grave` | Toggle terminal integrado |
| `Ctrl+Shift+F` | Buscar no projeto |
| `Ctrl+Space` | Autocomplete LSP |
| `F12` | Go to Definition |
| `Shift+F12` | Find References |
