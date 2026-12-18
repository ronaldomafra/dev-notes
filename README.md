# <img src="data/icons/hicolor/scalable/apps/io.github.ronaldomafra.DevNotes.svg" height="56" align="top"/> Dev Notes

**Notas em Markdown para quem desenvolve, no GNOME, com diagramas e desenho livre que funcionam totalmente offline.**

O Dev Notes é um fork do [Folio](https://github.com/toolstack/Folio). Ele mantém o editor de Markdown limpo, quase WYSIWYG, do Folio e acrescenta o que me faltava no dia a dia de código: pastas, diagramas Mermaid, um editor **draw.io** embutido, um quadro branco **Excalidraw** embutido, notas formatadas como no GitHub, a documentação dos seus projetos dentro do app (sem cópia) e um **servidor MCP** para que agentes como Claude Code e Codex leiam e escrevam suas notas.

As notas continuam sendo arquivos `.md` comuns, e os desenhos, arquivos `.svg` ao lado delas. Git, VS Code, Obsidian e GitHub leem tudo.

🇺🇸 [Read in English](README.en.md)

![Dev Notes: uma nota com seu diagrama Mermaid](docs/images/01-main.png)

## O que muda em relação ao Folio

| | Folio | Dev Notes |
|---|---|---|
| Organização | notebooks com notas | notebooks com **pastas em árvore**, visão geral em cartões |
| Leitura | só o editor | nota abre **formatada** (tabelas, links entre notas, imagens, diagramas); `Ctrl+R` edita |
| Tabelas no editor | texto com `\|` | **grade** até o cursor entrar nela |
| Diagramas | — | **Mermaid** ao vivo; **draw.io** e **Excalidraw** embutidos, offline; o desenho fica num `.svg` editável ao lado da nota |
| Documentação de projetos | — | **notebooks em qualquer pasta** e **pastas vinculadas** (o `docs/` do projeto dentro do notebook, sem cópia, somente leitura até você liberar) |
| Agentes de IA | — | **servidor MCP** (`devnotes-mcp`): o agente busca, lê e cria notas, vincula pastas e gera diagramas draw.io, pedindo permissão antes de mexer nas pastas dos seus projetos |

### No dia a dia de desenvolvimento

- **A documentação do projeto mora ao lado do código** e aparece no app: vincule `~/projetos/app/docs` a um notebook e navegue pelo README, ADRs e guias formatados, com os links entre eles funcionando.

  ![Pasta docs de um projeto vinculada ao notebook e lida formatada](docs/images/07-reading-linked-folder.png)

- **O agente escreve com você.** Peça ao Claude Code ou ao Codex: *"documente o fluxo de pagamento em Backend/Payment flow, com um diagrama"*. Ele cria a nota e um diagrama draw.io de verdade, que você abre e ajusta no editor do app. A captura abaixo saiu exatamente assim: o roteiro de capturas chama o `devnotes-mcp` como um agente chamaria (`create_note` e depois `create_diagram`).

  ![Nota e diagrama draw.io criados por um agente pelo servidor MCP](docs/images/09-mcp-agent-note.png)

- **Contexto para o agente**: ele busca nas suas notas (`search_notes`) e lê a documentação vinculada antes de mexer no código, e você vê tudo o que ele escreveu no app, em arquivos `.md` comuns, versionáveis no git.

## Recursos

- **Editor de Markdown**:
  - quase WYSIWYG;
  - títulos, negrito, itálico, tachado, destaque, links, código, listas, checklists, citações, blocos de código, tabelas e imagens.
- **Barra de ferramentas flutuante**:
  - arraste para onde quiser, ou fixe em qualquer lado do editor;
  - largura do texto e margens ajustadas na própria barra.
- **Pastas** dentro dos notebooks, em árvore. Notas e pastas se organizam arrastando e soltando; **F2** renomeia; a lista pode ser alargada pela borda.
- **Salvamento automático**: a nota é gravada um instante depois que você para de digitar e ao sair da janela.
- **Visão geral do notebook**: cartões de pastas e notas que você organiza livremente, com prévia ao passar o mouse.
- **Notas formatadas**: a nota abre como página (tabelas, links entre notas, imagens, diagramas); **Ctrl+R** ou o lápis do cabeçalho alternam para editar, e um duplo clique edita naquele trecho. No editor, as tabelas aparecem como grade até o cursor entrar nelas.
- **Mermaid**: blocos ` ```mermaid ` são desenhados ao vivo num painel lateral enquanto você digita, e cada diagrama pode ser exportado em SVG.
- **Editor draw.io (embutido)**:
  - transforme um diagrama Mermaid em diagrama draw.io, ou comece um novo;
  - mova formas, ligue-as e depois anote com lápis, texto solto e post-its.
- **Quadro branco Excalidraw (embutido)**: esboços com traço de mão e desenho livre.
- **Os desenhos ficam na nota**:
  - cada desenho é salvo como `assets/<nota>-….drawio.svg` ou `….excalidraw.svg` e entra na nota como link `![…](…)`;
  - ele aparece no painel de prévia da nota, e um clique em **Edit** abre de novo;
  - o arquivo é um SVG normal que guarda o desenho editável.
- **Notebooks em qualquer pasta**: aponte um notebook para uma pasta que já existe. Mudanças feitas por outros programas aparecem sozinhas.
- **Pastas vinculadas**: mostre a pasta de documentação de um projeto dentro de um notebook, ao vivo e sem cópia. Ela fica somente leitura até você permitir a edição.
- **Servidor MCP para agentes** (Claude Code, Codex…): o agente lê, busca e cria notas, vincula pastas de projeto e gera diagramas draw.io. Antes de mexer em pastas de projeto, ele pede sua permissão.
- **Funciona offline**: draw.io, Excalidraw e Mermaid vêm dentro do app, e o app não tem permissão de rede.
- Roda **ao lado do Folio**: ID, configurações e pasta de notas separados.

## Instalação

O Dev Notes ainda não está no Flathub. Compile e instale localmente com Flatpak:

```bash
# Uma vez: ferramentas Flatpak e o SDK do GNOME 50
sudo apt install flatpak flatpak-builder        # ou o equivalente da sua distribuição
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak install --user flathub org.gnome.Sdk//50 org.gnome.Platform//50

# Compilar e instalar (instalação do usuário)
git clone https://github.com/ronaldomafra/dev-notes.git
cd dev-notes
./build.flatpak.sh

# Executar
flatpak run io.github.ronaldomafra.DevNotes
```

As versões publicadas também trazem um pacote `DevNotes.flatpak`, gerado pelo workflow do GitHub. Para instalar: `flatpak install --user DevNotes.flatpak`.

As notas ficam em `~/.var/app/io.github.ronaldomafra.DevNotes/data`. Para mudar, use **Preferences → Notes Storage Location**, ou aponte cada notebook para a sua própria pasta.

## Como usar

> A interface está em inglês; os nomes dos botões e menus aparecem aqui como no app.

### 1. Notebooks, pastas e notas

- Os **notebooks** ficam na coluna estreita à esquerda. Crie um pelo menu (☰) → **New Notebook** (`Ctrl+Shift+N`).
  - No campo **Location**, escolha uma pasta que já existe (por exemplo `~/projetos/meu-app/docs`) para editar os arquivos que estão nela.
- **Pastas**: botão de pasta no topo da lista (`Ctrl+Alt+N`).
- **Notas**: `+` (`Ctrl+N`). A nota nova vai para a pasta selecionada.
- **Arrastar e soltar** organiza notas e pastas: sobre uma pasta, entra nela; sobre uma nota, vai para a pasta dela; no espaço vazio da lista, vai para a raiz. Também há **Move to Folder…** no menu da nota.
- **F2** renomeia a pasta ou nota selecionada (no editor, a nota aberta).
- Para ver nomes longos, **arraste a borda direita da lista** para alargá-la; um duplo clique na borda volta ao padrão.
- As notas são **salvas sozinhas** 2 s depois que você para de digitar e ao sair da janela (Preferences → Enable autosave).

### 2. Escrevendo

A barra de ferramentas flutua sobre o editor:

- arraste pela alça (⠿);
- **Toolbar Position** fixa a barra no topo, na base, à esquerda ou à direita, e ajusta a opacidade;
- **Text Width and Margins** (`↔`) ajusta a largura do texto.

| Atalho | Ação | Atalho | Ação |
|---|---|---|---|
| `Ctrl+B` | Negrito | `Ctrl+Shift+L` | Lista com marcadores |
| `Ctrl+I` | Itálico | `Ctrl+Shift+O` | Lista numerada |
| `Ctrl+T` | Tachado | `Ctrl+Shift+X` | Checklist |
| `Ctrl+H` | Destaque | `Ctrl+Shift+Q` | Citação |
| `Ctrl+K` | Link | `Ctrl+Shift+C` | Bloco de código |
| `Ctrl+Enter` | Linha horizontal | `Ctrl+Shift+T` | Tabela |
| `Ctrl+F` | Buscar notas | `Ctrl+S` | Salvar |
| `Ctrl+Shift+G` | Visão geral do notebook | `F9` | Mostrar ou ocultar a barra lateral |
| `Ctrl+R` | Alternar entre ler e editar | `F2` | Renomear pasta ou nota |

### 3. Diagramas Mermaid

Escreva um bloco ` ```mermaid `, ou use o botão **Insert Mermaid Diagram** da barra. O painel **Diagram Preview** abre sozinho e redesenha o diagrama enquanto você digita:

- um erro de sintaxe aparece embaixo do diagrama, e o último desenho válido continua na tela;
- um clique no diagrama leva o cursor até o código dele;
- passe o mouse sobre um diagrama para **Copy SVG** ou **Save SVG…**.

### 4. Visão geral do notebook

O botão de grade ao lado do botão da barra lateral (`Ctrl+Shift+G`) mostra o notebook ou a pasta atual em cartões:

- passe o mouse sobre uma nota para ler sem abrir;
- passe o mouse sobre uma pasta para ver o que tem dentro;
- arraste os cartões para qualquer lugar, como numa área de trabalho; solte uma nota sobre o cartão de uma pasta para movê-la. **Arrange** (botão de grade ou clique direito no fundo) organiza por nome ou pela última edição;
- clique para abrir.

![Visão geral do notebook com a prévia de uma nota](docs/images/02-overview.png)

### 5. Editando um diagrama no draw.io: formas, lápis e anotações

Passe o mouse sobre um diagrama no painel de prévia e clique em **Edit**. O diagrama Mermaid abre no draw.io, numa janela própria:

- mova formas, ligue-as e acrescente novas pela biblioteca de formas;
- use o **lápis** (mão livre) para circular coisas, escrever texto solto ou colar post-its;
- o menu **Editor Appearance** no cabeçalho troca o layout do draw.io: *Whiteboard* (o padrão), *Classic* (biblioteca de formas) ou *Hand-drawn sketch*;
- **Save** (`Ctrl+S`) grava `assets/<nota>-diagrama-N.drawio.svg`.

![draw.io com um círculo a lápis, texto solto e um post-it](docs/images/03-drawio.png)

Depois do primeiro salvamento, a nota passa a ter um link para o desenho. O código Mermaid original fica logo abaixo do link como backup (` ```mermaid-original `), para você ainda poder consultar ou reimportar. A partir daí o painel mostra o desenho:

- **Edit** abre o desenho de novo;
- **Reimport from Mermaid** troca o desenho pelo diagrama do código de backup.

![A nota agora mostra o desenho editado](docs/images/04-note-with-drawing.png)

### 6. Desenhos e diagramas novos pela barra

- **Insert draw.io Diagram** abre um diagrama draw.io vazio.
- **Insert Drawing** abre um quadro branco Excalidraw para desenho livre e esboços.

Ao salvar, o desenho vai para `assets/` e o link entra onde o cursor estava. O menu do app também tem **New Diagram**, **New Drawing** e **Open Diagram or Drawing…**, para desenhos que não pertencem a uma nota.

![Quadro branco Excalidraw](docs/images/05-excalidraw.png)

![Uma nota com um diagrama draw.io e um desenho Excalidraw](docs/images/06-note-with-drawings.png)

Os arquivos são SVGs comuns. Aparecem em qualquer visualizador de Markdown (o GitHub também), e o desenho editável fica salvo dentro do SVG.

### 7. Pastas vinculadas

No menu do notebook (clique com o botão direito no notebook), **Link Folder…** escolhe uma pasta do seu computador, por exemplo `~/projetos/app-x/docs`. Ela aparece dentro do notebook com um ícone de vínculo, e um notebook pode ter quantas pastas vinculadas você quiser:

- só entram arquivos `.md` e `.txt`; `.git`, `node_modules`, `build` e afins ficam de fora;
- nada é copiado: o que mudar na pasta aparece sozinho no app;
- as notas abrem **somente leitura**. O botão **Allow Editing** libera aquela pasta até você fechar o app;
- ao vincular, você pode dar um **apelido** à pasta, o nome dela no notebook. Para trocar depois, use **Rename…** no menu da pasta; a pasta no disco continua com o nome dela;
- **Unlink Folder…** (menu da pasta) tira o vínculo e deixa os arquivos onde estão;
- pode vincular também uma pasta que contém o próprio notebook (por exemplo a pasta acima dele): a parte do notebook não aparece duplicada.

### 8. Notas formatadas (modo leitura)

As notas abrem **formatadas**, como no GitHub: tabelas com grade, código destacado, imagens, links, diagramas Mermaid e desenhos.

- **Ctrl+R** ou o lápis no cabeçalho alternam entre ler e editar;
- um **duplo clique** num trecho abre o editor naquela linha;
- links para outras notas (`[Guia](Guias/01%20-%20Jira.md)`) abrem a nota no app; links para a web vão para o navegador;
- notas novas ou vazias abrem direto no editor;
- para abrir sempre editando, desligue **Preferences → Open notes formatted**.

No **editor**, as tabelas também aparecem como grade. Clique nela, ou leve o cursor para dentro, e o texto com `|` volta para você editar; o arquivo nunca muda por causa da grade.

![Tabela mostrada como grade no editor](docs/images/08-table-grid-editor.png)

A página não acessa a rede, e scripts escritos dentro de uma nota não rodam.

### 9. Servidor MCP para agentes

O Dev Notes traz um servidor [MCP](https://modelcontextprotocol.io) (`devnotes-mcp`) para agentes como Claude Code e Codex. Ele já vem no Flatpak e não precisa de Node nem Python.

```bash
# Claude Code
claude mcp add dev-notes -- flatpak run --command=devnotes-mcp io.github.ronaldomafra.DevNotes
```

```toml
# Codex (~/.codex/config.toml)
[mcp_servers.dev-notes]
command = "flatpak"
args = ["run", "--command=devnotes-mcp", "io.github.ronaldomafra.DevNotes"]
```

Exemplos de pedidos ao agente:

- "Veja o que tem em `~/projetos/app-x/docs` e vincule ao notebook *App X*."
- "Crie a nota *Backend/Fluxo de login* com um diagrama draw.io do fluxo."
- "Transforme o Mermaid da nota *Auth flow* em diagrama draw.io."

| Ferramentas | O que fazem |
|---|---|
| `list_notebooks`, `list_notes`, `read_note`, `search_notes` | ler e buscar |
| `create_notebook`, `create_folder`, `create_note`, `update_note`, `add_mermaid`, `delete_note` | escrever (apagar vai para a lixeira do app) |
| `scan_folder`, `read_file`, `link_folder`, `unlink_folder`, `rename_linked_folder` | ver uma pasta do computador e vinculá-la a um notebook |
| `create_diagram`, `convert_mermaid_block`, `read_diagram`, `update_diagram` | diagramas draw.io editáveis, no mesmo formato do app |

**Permissões**: no armazenamento do próprio Dev Notes, o agente trabalha sem perguntar. Para alterar um notebook externo ou uma pasta vinculada, ou seja, suas pastas de projeto, ele pede permissão: no próprio chat do agente, quando ele suporta isso, ou numa janela do Dev Notes. As opções são *uma vez*, *nesta sessão* ou *negar*. Com `--read-only`, o servidor só oferece as ferramentas de leitura. A pasta `~/.var/app/io.github.ronaldomafra.DevNotes/cache/dev-notes/mcp.log` registra os agentes que se conectaram.

## Desenvolvimento

| O quê | Como |
|---|---|
| Compilar e instalar o Flatpak | `./build.flatpak.sh` |
| Teste automático de ponta a ponta (usa o app de verdade) | `tools/selftest.sh <pasta-de-saída>`: mostra `PASS`/`FAIL` e salva capturas. Feche o Dev Notes antes. |
| Gerar de novo as capturas do README | `tools/screenshots.sh`: usa notas de exemplo numa pasta temporária; suas notas não são tocadas. |
| Testar o servidor MCP (`devnotes-mcp`) | `tools/mcp-test.sh`: conversa com o servidor numa pasta temporária e confere as respostas. Precisa de sessão gráfica (o draw.io roda fora da tela). |
| Atualizar o draw.io embutido | `tools/update-drawio.sh <versão> <sha256>`: baixa o `draw.war` e copia a versão enxuta para `web/drawio` |
| Recompilar o Excalidraw embutido | `tools/build-excalidraw.sh`: `npm ci` + Vite, saída em `web/excalidraw/app` (precisa de Node.js; só ao mudar `web/excalidraw/src`) |

Mapa do código:

- `src/ui/edit_view/`: editor, painel de prévia e o fluxo nota ↔ desenho.
- `src/ui/diagram/`: a janela do editor draw.io/Excalidraw.
- `src/mermaid/`: página de prévia, página do modo leitura (`reader.html`, com o `marked`) e página que hospeda o draw.io.
- `src/ui/widgets/markdown/`: o editor de Markdown e a grade de tabelas (`table_grid.vala`).
- `lib/linked_folders.vala`: pastas vinculadas.
- `mcp/`: o servidor MCP (`devnotes-mcp`); plano e decisões em [docs/PLANO-MCP.md](docs/PLANO-MCP.md).
- `web/`: os editores embutidos.

Planos e decisões estão em [docs/BACKLOG.md](docs/BACKLOG.md) e [docs/PLANO-DIAGRAMAS.md](docs/PLANO-DIAGRAMAS.md).

Os nomes internos de classe continuam `Folio.*`, para facilitar trazer mudanças do projeto original.

## Créditos e licenças

- O Dev Notes é licenciado sob **GPL-3.0-or-later**, como o Folio. Veja [COPYING](COPYING).
- Baseado no [Folio](https://github.com/toolstack/Folio), de Greg Ross e colaboradores, que por sua vez é um fork do [Paper](https://gitlab.com/posidon_software/paper), de Zagura.
- Componentes embutidos:
  - [draw.io](https://github.com/jgraph/drawio): Apache-2.0, © JGraph Ltd;
  - [Excalidraw](https://github.com/excalidraw/excalidraw): MIT;
  - [Mermaid](https://github.com/mermaid-js/mermaid): MIT;
  - [marked](https://github.com/markedjs/marked): MIT.
- Detalhes, versões e avisos de marca: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

O Dev Notes não é afiliado nem endossado pelos projetos Folio, draw.io/JGraph, Excalidraw, Mermaid ou marked.
