# Backlog — dev-notes (fork do Folio)

Lista de mudanças pedidas para adaptar o Folio ao uso em desenvolvimento.
Status: `[ ]` pendente · `[~]` em andamento · `[x]` feito

## 0. Base do fork
- [x] Renomear app ID `com.toolstack.Folio` → `io.github.ronaldomafra.DevNotes` (nome exibido: "Dev Notes") para rodar ao lado do Folio oficial
  - schema GSettings, caminho dconf, pasta de notas padrão (`~/.var/app/io.github.ronaldomafra.DevNotes/data`), D-Bus, search provider, ícones, .desktop e prefixo de recursos — tudo separado do Folio
  - nomes internos de classe (`Folio.*`) mantidos para facilitar merge com o upstream
- [x] Manifesto Flatpak (`io.github.ronaldomafra.DevNotes.json`) apontando para o código local (`"type": "dir"`)
- [x] Ambiente de build: `org.gnome.Sdk//50` (usuário) + `flatpak-builder` do apt → `./build.flatpak.sh`
  - Atenção: no kernel 7.0 o `org.flatpak.Builder` (flatpak) falha com `linkat` ao criar o cache ostree; usar o `flatpak-builder` do sistema.
  - Se um build falhar ao criar o cache, a pasta `--state-dir` fica sem `objects/` e precisa ser apagada (ou trocada) antes de tentar de novo.

## 1. Mermaid — visualização e edição
- [x] Renderizar blocos ` ```mermaid ` como diagrama — painel "Diagram Preview" ao lado do editor (WebKitGTK 6.0 + mermaid.js 12.4.1 embutido, offline)
- [x] Editar o diagrama com pré-visualização ao vivo (código ↔ diagrama): atualiza enquanto digita; erro de sintaxe aparece embaixo sem apagar o último desenho válido; o bloco sob o cursor fica destacado; clicar no diagrama leva o cursor ao código
- [x] Exportar: "Copy SVG" e "Save SVG…" em cada diagrama (aparecem ao passar o mouse)
- O painel aparece sozinho quando a nota tem blocos mermaid; botão na barra (ícone de painel duplo) liga/desliga; largura lembrada (`mermaid-preview`, `mermaid-preview-width`)

Notas técnicas:
- O runtime GNOME 50 já traz **WebKitGTK 6.0** → dá para embutir um `WebKit.WebView` com `mermaid.js` empacotado (offline, sem Node).
- Possível abordagem: o bloco no editor mostra um widget de preview (ancorado via `Gtk.TextChildAnchor`) com botão "editar", que abre um painel dividido código | diagrama.
- Exportar diagrama como SVG/PNG (opcional).

## 2. Editor — mais formatação
Atalhos: Ctrl+Shift+L marcadores · Ctrl+Shift+O numerada · Ctrl+Shift+X checklist · Ctrl+Shift+Q citação · Ctrl+Shift+C bloco de código · Ctrl+Shift+T tabela
Hoje a barra tem: tipo de título, negrito, itálico, tachado, destaque, link, código inline, linha horizontal.
- [x] Listas: marcadores, numerada, checklist `- [ ]` (alternam on/off, funcionam em várias linhas selecionadas)
- [x] Citação (`>`)
- [x] Bloco de código (envolve a seleção; cursor após ``` para digitar a linguagem)
- [x] Tabela (modelo 3 colunas)
- [x] Imagem (copia para `assets/` ao lado da nota e insere link relativo)
- [x] Inserir bloco Mermaid (modelo de fluxograma)
- [ ] (avaliar) sublinhado, sobrescrito/subscrito — não são Markdown padrão

## 3. Margem / largura do texto direto no editor
- [x] Controle de largura do texto + margens laterais na própria barra (botão ↔), sem abrir Preferências
- Nota técnica: já existe o setting `note-max-width` e o `edit_view.vala` reage a mudanças em tempo real → basta um slider/popover que grava nesse setting.

## 4. Barra de ferramentas flutuante
- [x] Ferramentas em popup flutuante semitransparente sobre o editor (opaca ao passar o mouse; opacidade ajustável)
- [x] Arrastável (posição livre, pela alça à esquerda)
- [x] Fixável (dock) em: topo, base, lateral esquerda, lateral direita
- [x] Lembrar posição/modo entre sessões (GSettings)
- Nota técnica: `Gtk.Overlay` sobre o `scrolled_window` do `edit_view`; orientação da barra muda conforme o dock (vertical nas laterais); opacidade via CSS, ficando opaca no hover.

## 5. Pastas dentro dos notebooks
- [x] Criar pastas (e subpastas) dentro de um notebook — botão de pasta no topo da lista, Ctrl+Alt+N, ou menu da pasta
- [x] Lista de notas em árvore: pastas expansíveis/recolhíveis + notas (estado de expansão mantido)
- [x] Criar nota dentro de uma pasta específica (vai para a pasta selecionada — mostrada como subtítulo — ou "New Note Here" no menu da pasta)
- [x] Renomear / excluir pasta (excluir → lixeira, preservando a estrutura; restaurar volta para a mesma pasta)
- [x] Mover nota entre pastas: "Move to Folder…" no menu da nota e arrastar a nota sobre a pasta
- [ ] Mover pasta entre notebooks (opcional)
- Pastas sem notas e não vazias (ex.: `assets/` com imagens) ficam ocultas na árvore
- Busca mostra lista plana com a pasta no subtítulo

Notas técnicas (estado atual):
- No disco, notebook = pasta de primeiro nível em `notes-dir`; `LocalNotebook.load ()` lê **só um nível** de arquivos — subpastas são ignoradas.
- Pasta no fork = subdiretório real no disco (continua compatível com git/editores externos).
- Impactos:
  - `Note` precisa de caminho relativo ao notebook (`pasta/sub/nota.md`); `Note.id` hoje é `notebook/nome` e é usado para restaurar a última nota aberta (`WindowState.note`) e no search provider.
  - `LocalNotebook.load ()` recursivo, ignorando ocultos (`.notebook_info`, `.trash`, `.git`).
  - Sidebar: trocar a lista plana por `Gtk.TreeListModel` + `Gtk.TreeExpander`.
  - Lixeira (`trash.vala` / `TrashedNotebook`) e "Todas as notas" precisam lidar com subpastas.
  - Links entre notas (`[](nota)`) precisam resolver caminhos com pasta.

## 6. Caminho (path) próprio por notebook
Objetivo: cada notebook pode apontar para qualquer pasta do disco (ex.: `~/projetos/x/docs`), para ver/editar os mesmos arquivos em outros programas (VS Code, Obsidian, git, gerenciador de arquivos).
- [x] Ao criar notebook: campo "Location" (vazio = pasta padrão; ou digitar/escolher qualquer pasta)
- [x] Editar notebook: ver e alterar o caminho (externos); "Open Folder" no menu do notebook
- [x] Notebook externo mostra no app um nome próprio (padrão = nome da pasta), independente do nome da pasta
- [x] Renomear notebook externo **não** renomeia a pasta no disco
- [x] Excluir notebook externo = "Remove from Dev Notes" (nunca apaga a pasta); confirmação explícita
- [x] Avisar se a pasta configurada não existir mais (toast ao abrir; editar o notebook para reapontar)
- [x] Recarregar automaticamente quando arquivos/pastas forem criados, apagados ou renomeados fora do app (`Gio.FileMonitor` em cada pasta do notebook aberto) — vale também para notebooks normais
- Registro dos externos: `~/.var/app/io.github.ronaldomafra.DevNotes/config/dev-notes/external-notebooks.ini` (nada é escrito na pasta do projeto)
- Em notebooks externos só aparecem `.md`, `.markdown` e `.txt`
- [ ] (opcional) "Abrir no terminal" / "Abrir no VS Code" a partir do notebook

Notas técnicas (estado atual):
- `LocalNotebook.path` = `notes_dir/<nome>` — o nome do notebook **é** o nome da pasta; renomear renomeia a pasta.
- Metadados (cor, ícone, rótulo) ficam em `<pasta do notebook>/.config/` → numa pasta de projeto isso cria um `.config/` indesejado (e pode colidir com um `.config` existente). Proposta: para notebooks externos, guardar os metadados no app (ex.: `notes-dir/.notebooks.json` com `{nome, caminho, cor, ícone, ordem}`), deixando a pasta do projeto intocada.
- `Provider.update_data ()` hoje só varre `notes_dir`; passa a juntar notebooks de `notes_dir` + registro de externos.
- Hoje a única proteção contra edição externa é `Note.validate_save ()` (compara mtime ao salvar); com monitor de arquivos a nota aberta pode recarregar ou avisar conflito.
- Flatpak: `--filesystem=home` cobre pastas dentro de `~`; fora de `~` (ex.: `/mnt`, `/media`) precisa de permissão extra ou usar o portal de arquivos (`Gtk.FileDialog`).
- Se combinado com o item 5 (pastas), as subpastas do diretório externo aparecem como pastas do notebook.

## 7. Editor visual de Mermaid (arrastar, ligar pontos)
> **Fase 0 (prova de conceito) feita em 2026-12-13** — ver [PLANO-DIAGRAMAS.md §8](PLANO-DIAGRAMAS.md). Próximo: fase 1 (painel mostra imagens) e fase 2 (fluxo completo na nota). Referência do usuário: app.diagrams.net (draw.io).

Pedido: editar diagramas como nos programas de desenho — colocar formas, arrastar, ligar com setas — sem escrever o código.
**Decisões (2026-12-13)** — detalhes em [PLANO-DIAGRAMAS.md §6](PLANO-DIAGRAMAS.md):
- [ ] Botão "Editar" na visualização do Mermaid → converte para draw.io → edição livre (formas, setas, lápis, texto, notas)
- [ ] Ao salvar: diagrama vira imagem `.drawio.svg` na nota; o código Mermaid fica no arquivo **só como backup/referência** (bloco `mermaid-original`, não renderizado)
- [ ] Ao editar de novo: opção "Reimportar do Mermaid original" (descarta edições, com confirmação)
- [ ] draw.io **embutido em versão enxuta** (offline; sem templates, outros idiomas, MathJax, servidor Java, integrações online); guardado no repositório (ver plano §6.5)
- [ ] Editor em **janela própria**; desenhos em **`assets/`** (decidido 2026-12-13)
- [ ] draw.io e Excalidraw **embutidos no próprio repositório** (`web/`), sem repositório separado e sem internet para montar/usar; Excalidraw via API, sem fork (plano §6.5)

<details><summary>Ideia inicial (substituída)</summary>

- Abrir um bloco ` ```mermaid ` num editor visual e salvar de volta como código Mermaid; nós, ligações, desfazer; código como fonte — descartado porque o Mermaid não guarda posições.
</details>

Notas técnicas:
- Mermaid **não guarda posições**: o layout é automático. Posições livres só valeriam dentro do Dev Notes (guardadas num comentário `%%`), e o diagrama renderizado (no app, GitHub, VS Code) continuaria com o layout automático.
- Implementação natural: dentro do mesmo WebView da pré-visualização (HTML/JS), com um modelo de grafo ↔ parser/gerador de código flowchart.

**Decisão (2026-12-11): estilo draw.io (posição livre).** Ainda **não implementar** — aguardando referências.
- Avaliar: draw.io (importa Mermaid), Excalidraw + `@excalidraw/mermaid-to-excalidraw` (MIT, converte Mermaid → elementos editáveis), tldraw.
- Questão em aberto: onde guardar o desenho livre (comentário `%%` no bloco, arquivo `.excalidraw`/`.drawio` ao lado da nota, ou SVG exportado + código Mermaid).

**Direção escolhida (2026-12-11): Excalidraw para desenho + draw.io para diagramas.**
- draw.io em *embed mode* (editor web da jgraph, empacotado offline no WebView, controlado por postMessage; a ação `load` aceita Mermaid e converte em diagrama editável).
- Fluxo: botão "Editar no draw.io" no bloco mermaid → converte → edição livre → salva `<nome>.drawio.svg` ao lado da nota (SVG com o diagrama embutido: abre no draw.io desktop, extensão do VS Code, e o GitHub mostra como imagem) → nota recebe `![](…drawio.svg)`.
- Conversão Mermaid → draw.io é **de mão única** (o draw.io não gera Mermaid de volta). Em aberto: manter o bloco mermaid original junto ou substituir.
- Alternativa leve: não empacotar e abrir o `.drawio.svg` no draw.io desktop instalado (Flathub) — o pacote web do draw.io é grande.
- Confirmar licença (LICENSE do jgraph/drawio, Apache 2.0) e não usar nome/logo de forma que sugira endosso.

## 8. Desenho e anotações à mão livre (estilo sketchnote)
> **Prova de conceito feita em 2026-12-13** (Excalidraw embutido, offline) — ver [PLANO-DIAGRAMAS.md §8](PLANO-DIAGRAMAS.md). Referência do usuário: Excalidraw.

Pedido: ferramenta para desenhar e fazer anotações "na tela", estilo sketchnote. **Não implementar ainda.** Escolha do usuário: **Excalidraw** (embutido no WebView, salva `<nome>.excalidraw.svg` ao lado da nota, imagem na nota).
- [ ] Definir o alvo: (a) desenhar *por cima* da nota/tela (marcador, setas, destaque) ou (b) um bloco/página de desenho dentro da nota (tipo Excalidraw/Rnote)
- [ ] Caneta, marca-texto, borracha, formas, texto, cores, desfazer
- [ ] Formato de arquivo que outros programas abram (SVG/PNG, `.excalidraw`)

Referências levantadas:
- Excalidraw (excalidraw.com) — quadro branco com traço "à mão", MIT, embutível em WebView
- tldraw (tldraw.com) — quadro branco infinito, SDK para embutir
- Rnote (github.com/flxzt/rnote) — notas à mão/anotar PDF, **GTK4 + Rust** (mesma pilha visual do app)
- Xournal++ — anotar PDF, escrita à mão
- Gromit-MPX — desenhar por cima de qualquer janela (X11/Wayland), anotação de apresentação
- wayscriber, Pensela, DrawPen — outras ferramentas de anotar a tela

## 9. Visão geral do notebook na área principal ✅ (2026-12-11)
Pedido: mostrar pastas e notas como cards quando nenhuma nota está aberta (referência: mockup "Dev Notes – visão geral do notebook"), podendo arrastar para organizar; nome da nota menor na lista lateral.
- [x] Cards de pastas (ícone, data, nome, "N pastas · N notas") e de notas (título, resumo, pasta, data)
- [x] **Área livre, como uma área de trabalho** (ajuste após teste do usuário): cada card é arrastado para qualquer posição e fica lá; o card movido fica por cima; posições salvas em `~/.config/dev-notes/overview-layout.ini` (nada na pasta do notebook); itens novos vão para o primeiro espaço livre
- [x] Soltar uma nota sobre um card de pasta move a nota para a pasta
- [x] "Organizar" (botão de grade ou clique direito no fundo): por última edição ou por nome
- [x] Prévia ao passar o mouse, desenhada na própria área (não em janela popup): pasta → conteúdo clicável; nota → **só o conteúdo** renderizado (sem nome, já visível no card)
- [x] Na prévia da pasta, passar o mouse sobre uma nota mostra a prévia dela ao lado (ou abaixo, se não houver espaço)
- [x] Clique (sem arrastar) abre a pasta/nota; trilha "Notebook › Pasta"; "Subfolders" mostra também as notas das subpastas (desligado por padrão)
- [x] Botão "Visão geral" no cabeçalho da nota (Ctrl+Shift+G); opção em Preferências
- [x] Lista lateral: na árvore de pastas a nota ocupa uma linha (ícone, nome menor, data à direita)

## 10. Publicação para a comunidade (2026-12-14)
Pedido: deixar o projeto limpo e claro, com README e imagens de instruções de uso (divulgação no LinkedIn depois).
- [x] README em português do Brasil (`README.md`, o que o GitHub mostra) e em inglês (`README.en.md`) com recursos, instalação, uso passo a passo e créditos
- [x] Capturas geradas pelo próprio app: `tools/screenshots.sh` (`src/docshots.vala`, notas de exemplo numa pasta temporária) → `docs/images/`
- [x] Metainfo (resumo, descrição, capturas, release 1.0.0, URLs do GitHub), `.desktop`, "About Dev Notes" com créditos ao Folio/Paper e aos editores embutidos
- [x] `THIRD_PARTY_NOTICES.md` (licenças de draw.io, Excalidraw, Mermaid e Folio)
- [x] Excalidraw: textos de um desenho reaberto usavam fonte reserva → carrega as fontes e redesenha; no painel, SVG com fonte embutida é decodificado 2× (o WebKit só desenha o texto na segunda)
- [x] Removido o que veio do Folio e não é usado: `AppImage/`, `snap/`, `.gitlab-ci.yml`, `.github/workflows/snap-builder.yml`, `meta/` (capturas antigas), `web/excalidraw/dist/` (build velho, já no `.gitignore`)

## 11. Servidor MCP para agentes (Codex, Claude Code) — planejamento (2026-12-14)
Pedido: um MCP para ajudar a criar notas e importar notas de projetos, usando as ferramentas do app (nota, Mermaid, draw.io); apontar uma pasta e listar pastas, subpastas e arquivos de texto com filtro de tipo (padrão `.md` e `.txt`); criar um notebook e importar a pasta para ele **sem escrever na pasta de origem**.
- [x] Plano em [PLANO-MCP.md](PLANO-MCP.md), com as decisões do usuário (§7): `.txt` mantido; externos só leitura (escrita com permissão); pasta trazida para um notebook = **pasta vinculada sem cópia**; apagar livre no próprio Dev Notes (lixeira) e com permissão em externos/vinculadas; executável dentro do Flatpak
- [x] Fase 0 (prova): `devnotes-mcp` com `list_notebooks`/`read_note`, draw.io fora da tela, diálogo de permissão, elicitation confirmada no Claude Code e no Codex — ver [PLANO-MCP.md §8](PLANO-MCP.md)
- [x] Fase 1 (notas): listar, buscar, criar notebook/pasta/nota, alterar, inserir Mermaid, apagar (lixeira); permissão em notebooks externos — ver [PLANO-MCP.md §9](PLANO-MCP.md)
- [x] Fase 2 (app): pastas vinculadas — **Vincular pasta…**, somente leitura com **Permitir edição**, desvincular — ver [PLANO-MCP.md §10](PLANO-MCP.md)
- [x] Fase 3 (MCP): `scan_folder`, `read_file`, `link_folder`, `unlink_folder`; permissão para escrever em vínculos — ver [PLANO-MCP.md §11](PLANO-MCP.md)
- [x] Fase 4 (MCP): `create_diagram`, `convert_mermaid_block`, `read_diagram`, `update_diagram`
- [ ] Teste do usuário e nova versão no repositório
- [ ] Pasta vinculada cuja origem sumiu: aviso e opção de reapontar
- [ ] (achado) `icon_type` inválido em `external-notebooks.ini` derruba o app

## 12. Markdown formatado: modo leitura e tabelas (2026-12-14)

Pedido no teste do MCP: o editor herdado do Folio não desenha tabelas (só fonte monoespaçada e centralizada); no
Android Studio a mesma nota aparece formatada. Também: notas de subpastas pareciam fora da pasta na árvore.

- [x] Árvore: notas recuadas sob o nome da pasta (parecem dentro dela)
- [x] **Modo leitura** (decisão do usuário: "os dois, por default visualizar"): a nota abre formatada — tabelas,
  links, código, imagens, Mermaid e desenhos — por `marked` 18.4.1 (MIT, embutido) num WebView sem rede e sem
  scripts da nota (CSP com nonce). Botão de lápis no cabeçalho e **Ctrl+R** alternam; duplo clique edita naquele
  trecho; links para outras notas abrem a nota; links web vão para o navegador. Notas novas ou vazias abrem
  editando. Preferências → **Open notes formatted** desliga.
- [x] **Tabela dentro do editor**: com o cursor fora, uma grade de verdade (sobreposta; o texto da nota não muda);
  com o cursor dentro (ou clicando na grade), volta o texto com `|`, agora alinhado à esquerda.

## 13. Organização e segurança das notas (2026-12-15)

Pedido do usuário: "estou perdendo notas"; F2; arrastar e soltar; lista mais larga.

- [x] **Salvamento automático** ligado por padrão: a nota é gravada 2 s depois da última mudança (qualquer
  mudança, não só digitação), ao sair da janela e ao fechar. O arquivo é escrito num novo e renomeado por cima;
  uma falha ao gravar não fecha mais o app.
- [x] **Causa de perda corrigida**: quando o arquivo da nota aberta mudava no disco (agente, git, outro editor), o
  app carregava o texto novo mas o editor continuava no antigo; o que se digitava depois era descartado. Agora o
  editor passa a mostrar o texto novo, mantendo cursor e rolagem.
- [x] Salvar não recria mais o texto do editor (o histórico de desfazer fica).
- [x] Editando, a nota voltava sozinha para a visualização depois de um tempo (relato do usuário, 2026-12-16): o
  salvamento automático, sem conhecer a janela, tirava e repunha a seleção da nota, e o app a tratava como aberta de
  novo (padrão "abrir formatada"). Salvar não mexe mais na seleção, e a mesma nota mostrada de novo mantém o modo.
- [x] **F2** renomeia a pasta ou nota selecionada na lista; no editor, a nota aberta.
- [x] **Arrastar e soltar**: pastas também; sobre uma pasta entra nela, sobre uma nota vai para a pasta dela, no
  espaço vazio da lista vai para a raiz. Pastas vinculadas não se movem.
- [x] **Lista de notas mais larga**: arraste a borda direita da lista; duplo clique volta ao padrão. A largura fica
  salva.

## Testes
- `tools/selftest.sh [pasta]` roda o app instalado em modo de autoteste (`src/selftest.vala`): pasta temporária, configurações em memória, sem tocar nas notas reais. Exercita pastas, notas em pastas, mover nota, Mermaid (renderização, erro, clique → código, liga/desliga), notebook externo e recarga por mudança externa; salva capturas em `<pasta>/shots`. Feche o Dev Notes antes de rodar.

## Correções após o primeiro teste (2026-12-11)
- Mermaid não aparecia: o WebKit não carrega `resource://` → a página e o mermaid.js agora são entregues direto (load_html + user script)
- Pastas: "New Folder" (botão/Ctrl+Alt+N) abre com local = raiz (dropdown para escolher outro); criar pasta não muda mais o destino; só um clique numa pasta a torna destino; clique na área vazia da lista volta para a raiz (botão direito: New Note / New Folder na raiz)
- "New Note Here" não criava a nota (ação disparada pelo caminho errado)
- WebKit criava `io.github.ronaldomafra.DevNotes/` dentro da pasta de notas → sessão efêmera + essa pasta é ignorada como notebook
- Barra flutuante: largura/posição/cheatsheet ficam sempre visíveis quando a barra encolhe
