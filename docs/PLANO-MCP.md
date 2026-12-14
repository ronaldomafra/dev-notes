# Plano: servidor MCP do Dev Notes

> Status: **planejamento** (2026-12-14). Decisões do usuário registradas na §7. Nada implementado; implementar só com ordem explícita.
>
> Pedido: um MCP para Codex, Claude Code e outros agentes ajudarem a criar notas e trazer notas de projetos.
> Ele usa as ferramentas do app (notas, Mermaid, draw.io), lista pastas e subpastas com filtro de tipo
> (padrão `.md` e `.txt`) e traz uma pasta de projeto para dentro de um notebook, **sem escrever na pasta apontada**.

## 1. O que o agente poderá fazer

- "Veja o que tem em `~/projetos/app-x/docs` e traga para o notebook *App X*."
- "Crie uma nota *Fluxo de login* na pasta *Backend* com um diagrama do fluxo."
- "Liste o que já tenho no notebook *App X* e acrescente a decisão de hoje na nota *Decisões*."
- "Transforme o Mermaid da nota *Auth flow* em diagrama draw.io."

## 2. Arquitetura

**Um segundo executável dentro do mesmo Flatpak**: `devnotes-mcp`, que fala MCP por stdio.

```
Codex / Claude Code ──stdio (JSON-RPC)──▶ flatpak run --command=devnotes-mcp io.github.ronaldomafra.DevNotes
                                              │
                                              ├─ lib/ (Provider, LocalNotebook, Note): as mesmas regras do app
                                              ├─ pastas de projeto: leitura (escrita só com permissão)
                                              ├─ WebKit fora da tela + web/drawio: gera os .drawio.svg
                                              └─ diálogo de permissão do Dev Notes (quando o cliente não pergunta)
```

O app já tem esse precedente: o `devnotes-search-provider` é um executável separado que reusa `lib/`.

- **Instalação**: vem com o app; não precisa de Node nem Python.
- **Mesmas regras do app**: nomes, pastas, lixeira, notebooks externos e a pasta de notas das Preferências.
- **draw.io**: usa o draw.io embutido (`web/drawio`) para gerar o SVG.
- **Protocolo MCP** escrito à mão com json-glib (`initialize`, `tools/list`, `tools/call`, `ping`, e `elicitation/create` para pedir permissão). É pouca coisa.
- **Limite do Flatpak**: `--filesystem=home`; pastas fora de `~` (por exemplo `/mnt`) não são alcançadas.
- **App aberto ao mesmo tempo**: o `Gio.FileMonitor` dos notebooks já faz o que o MCP criar aparecer sozinho. Se a nota aberta no app mudar por fora, o aviso de conflito que já existe (`Note.validate_save`) protege a edição.

### Como registrar nos agentes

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

Opção `--read-only` no executável: só as ferramentas de leitura aparecem.

## 3. Pastas vinculadas (recurso novo do app)

A forma de trazer uma pasta de projeto para um notebook é **vinculá-la**, como um link simbólico, **sem cópia**:

- A pasta de origem aparece **dentro do notebook** como uma subpasta com ícone de vínculo (🔗), mostrando os arquivos dela **ao vivo**. Arquivos criados, alterados ou apagados no projeto aparecem sozinhos (FileMonitor).
- Só entram os tipos do filtro escolhido (padrão `.md` e `.txt`; `.txt` continua `.txt`). Pastas como `.git`, `node_modules`, `build`, `dist`, `target`, `.gradle`, `.idea`, `.venv`, `__pycache__` ficam de fora; links simbólicos dentro da origem não são seguidos.
- **Somente leitura** no app: a nota abre com uma faixa "Pasta vinculada: somente leitura" e o botão **Permitir edição**, que pede confirmação. A permissão vale para aquela pasta até o app fechar.
- Diagramas e imagens de uma nota vinculada também gravariam na origem (`assets/`), então pedem a mesma permissão.
- **Nada é gravado na origem** para registrar o vínculo. O registro fica no app: `~/.var/app/io.github.ronaldomafra.DevNotes/config/dev-notes/linked-folders.ini` (notebook, nome da subpasta, caminho de origem, filtro).
- **Desvincular** remove só o vínculo; os arquivos da origem ficam intactos.
- Se a origem sumir, a pasta aparece com aviso (como já acontece com notebooks externos) e pode ser reapontada.
- Busca, visão geral, painel de diagramas e o provedor de busca do GNOME passam a enxergar as notas vinculadas.

Diferença para o **notebook externo** que o app já tem: o externo é um notebook inteiro que edita os arquivos no lugar; a pasta vinculada fica dentro de um notebook normal e é somente leitura até o usuário permitir.

O vínculo pode ser criado tanto pelo app (menu do notebook → **Vincular pasta…**) quanto pelo MCP (`link_folder`).

## 4. Ferramentas MCP (tools)

Os caminhos de nota são relativos ao notebook (`Backend/Auth flow.md`), como no app. A coluna **Permissão** diz quando o usuário precisa autorizar (ver §5).

### 4.1 Leitura

| Ferramenta | Parâmetros | Retorno |
|---|---|---|
| `list_notebooks` | — | nome, cor, tipo (normal/externo), nº de notas, pastas vinculadas |
| `list_notes` | `notebook`, `folder?`, `recursive=true` | árvore de pastas e notas (caminho, data, tamanho, se é vinculada) |
| `read_note` | `notebook`, `path` | conteúdo, `revision` (hash) e diagramas/desenhos ligados |
| `search_notes` | `query`, `notebook?` | notas que batem, com trecho |
| `scan_folder` | `path`, `extensions=[".md",".txt"]`, `max_depth=10`, `exclude=[…]`, `include_hidden=false` | pastas, subpastas e arquivos que passam no filtro, com tamanho, data e totais por pasta (para o agente mostrar antes de vincular) |
| `read_file` | `path` | lê um arquivo de uma pasta qualquer (somente leitura, limite de tamanho) |
| `read_diagram` | `notebook`, `path` | XML editável do draw.io |

### 4.2 Escrita

| Ferramenta | Parâmetros | Permissão |
|---|---|---|
| `create_notebook` | `name`, `color?` | não |
| `create_folder` | `notebook`, `path` | não em notebook normal; **sim** em externo/vinculada |
| `create_note` | `notebook`, `path`, `content` (falha se já existir) | não em notebook normal; **sim** em externo/vinculada |
| `update_note` | `notebook`, `path`, `content`, `mode=replace\|append\|prepend`, `revision?` (recusa se a nota mudou desde a leitura) | idem |
| `add_mermaid` | `notebook`, `path`, `code`, `after_heading?` | idem |
| `delete_note` | `notebook`, `path` → vai para a **lixeira do Dev Notes** (recuperável) | não em notebook normal; **sim** em externo/vinculada |
| `link_folder` | `notebook`, `source`, `name?`, `extensions=[".md",".txt"]`, `exclude?` → cria a pasta vinculada (cria o notebook se não existir) | não (a origem não é tocada) |
| `unlink_folder` | `notebook`, `folder` → remove só o vínculo | não |

### 4.3 Diagramas draw.io

| Ferramenta | Parâmetros | Permissão |
|---|---|---|
| `create_diagram` | `notebook`, `note`, `mermaid` **ou** `drawio_xml`, `caption?` → gera `assets/<nota>-diagrama-N.drawio.svg` e põe o link na nota, igual ao app | como a escrita (§4.2) |
| `convert_mermaid_block` | `notebook`, `note`, `index` → mesmo fluxo do botão **Edit** (o código fica como `mermaid-original`) | idem |
| `update_diagram` | `notebook`, `path`, `drawio_xml` | idem |

O SVG é gerado pelo draw.io embutido num WebKit fora da tela (`load` → `export xmlsvg`), o mesmo caminho do editor; o arquivo continua abrindo e editando no app.

## 5. Permissões e segurança

**O que pede permissão**: escrever, criar, apagar ou gerar diagrama em **notebook externo** ou **pasta vinculada** (ou seja, em pasta de projeto). No armazenamento próprio do Dev Notes as operações seguem sem perguntar, e apagar manda para a lixeira do app.

**Como pede**, nesta ordem:

1. **Pergunta do MCP no próprio agente** (`elicitation/create`), quando o cliente declara suporte no `initialize`: aparece no chat do Claude Code/Codex com "Permitir uma vez", "Permitir nesta sessão" ou "Negar".
2. **Diálogo do Dev Notes** na área de trabalho, quando o cliente não suporta: "*Claude Code* quer alterar `Decisões.md` em *App X* (pasta vinculada `~/projetos/app-x/docs`)", com as mesmas três opções.

A permissão nunca vem do próprio agente: um "sim" escrito pelo agente na chamada não vale. "Nesta sessão" vale só enquanto aquele processo `devnotes-mcp` estiver rodando e só para aquela pasta. Negar devolve um erro claro ao agente.

Outras regras:

- Caminhos com `..`, absolutos ou que escapem do notebook são recusados.
- `create_note` não sobrescreve; `update_note` com `revision` evita apagar edição feita no app.
- Limites de tamanho por arquivo lido e de itens por listagem (com paginação).
- `--read-only` para sessões só de consulta.
- Nenhum acesso à rede, como o resto do app.

## 6. Fases

| Fase | Entrega | Como validar |
|---|---|---|
| **0. Prova** | `devnotes-mcp` com `initialize`, `tools/list`, `list_notebooks`, `read_note`, registrado no Claude Code e no Codex. Testes: WebKit fora da tela exportando um draw.io; se Claude Code e Codex suportam `elicitation`; diálogo de permissão aberto pelo `devnotes-mcp` | O agente lista notebooks; o app aberto mostra uma nota criada pelo MCP; o SVG gerado abre no editor |
| **1. Notas** | §4.1 (menos `scan_folder`/`read_file`) e §4.2 para notebooks normais, incluindo `delete_note` para a lixeira | Script de teste JSON-RPC (`tools/mcp-test.sh`) numa pasta temporária, como o selftest |
| **2. Pastas vinculadas no app** | Registro, leitura ao vivo, filtro, ícone, somente leitura com **Permitir edição**, desvincular, aviso de origem ausente; busca/visão geral/painel enxergando as notas | Selftest: vincular uma pasta de exemplo, editar fora e ver atualizar; conferir por hash que a origem não mudou |
| **3. MCP: vincular e permissões** | `scan_folder`, `read_file`, `link_folder`, `unlink_folder`; escrita em externo/vinculada com pedido de permissão (§5) | Teste com permissão negada e concedida; origem intacta quando negada |
| **4. draw.io** | §4.3 | Diagrama criado pelo MCP abre no editor do app e aparece no painel da nota |
| **5. Extras** (opcional) | Desenho Excalidraw a partir de elementos; *resources* MCP (`devnotes://notebook/caminho`); *prompts* prontos ("documentar este projeto") | — |

## 7. Decisões do usuário (2026-12-14)

1. `.txt` continua `.txt`.
2. Notebooks externos: **somente leitura** pelo MCP; para escrever, **pedir permissão**.
3. Trazer uma pasta para um notebook existente: **pasta vinculada, sem cópia**, como um link simbólico (§3).
4. Apagar: **sim** nas notas do próprio Dev Notes (vai para a lixeira); em externos/vinculadas, **pedir permissão**.
5. Arquitetura: **executável dentro do Flatpak**.
