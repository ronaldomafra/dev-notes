# Plano: servidor MCP do Dev Notes

> Status: **fases 0 a 4 concluídas** (2026-12-14) — ver §8 a §11. Decisões do usuário na §7. Testado pelo usuário e lançado na versão 1.1.0.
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
| `scan_folder` | `path`, `extensions=[".md",".txt"]` (`["*"]` = todos), `max_depth=10`, `exclude=[…]`, `max_files=1000` (ocultos sempre de fora) | pastas, subpastas e arquivos que passam no filtro, com tamanho, data e totais por pasta (para o agente mostrar antes de vincular) |
| `read_file` | `path` | lê um arquivo de uma pasta qualquer (somente leitura, limite de tamanho) |
| `read_diagram` | `notebook`, `path`, `diagram?` | por desenho: XML editável do draw.io, textos das formas e das setas, `revision` e o Mermaid de origem (se guardado) |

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
| `rename_linked_folder` | `notebook`, `folder`, `new_name` → troca o apelido (nome no notebook); a pasta no disco não muda | não |

### 4.3 Diagramas draw.io

| Ferramenta | Parâmetros | Permissão |
|---|---|---|
| `create_diagram` | `notebook`, `path`, `mermaid` **ou** `drawio_xml`, `caption?`, `after_heading?`, `revision?` → gera `assets/<nota>-diagrama-N.drawio.svg` e põe o link na nota, igual ao app (com Mermaid, o código fica abaixo como `mermaid-original`) | como a escrita (§4.2) |
| `convert_mermaid_block` | `notebook`, `path`, `index=0`, `revision?` → mesmo fluxo do botão **Edit** (o código fica como `mermaid-original`) | idem |
| `update_diagram` | `notebook`, `path`, `diagram`, `mermaid` **ou** `drawio_xml`, `revision?` (do `read_diagram`) | idem |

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

## 8. Resultados da fase 0 (2026-12-14)

- `devnotes-mcp` (pasta `mcp/`) instalado no Flatpak; protocolo MCP por stdio escrito à mão (json-glib).
  A saída padrão fica só para o protocolo: o fd 1 original é guardado e tudo o mais (logs, avisos) vai para stderr.
- Ferramentas: `list_notebooks`, `read_note`. Opção `--read-only`.
- `tools/mcp-test.sh`: 23 verificações de protocolo e ferramentas numa pasta temporária (`DEVNOTES_NOTES_DIR`), mais as provas abaixo. Tudo passando.
- **draw.io fora da tela**: funciona. Mermaid → `.drawio.svg` (XML sem compressão no atributo `content`, igual ao editor) em ~2 s na primeira vez e ~0,1 s nas seguintes.
- **Diálogo de permissão**: `Adw.MessageDialog` como janela própria (o `Adw.AlertDialog` precisa de uma janela-mãe, que o processo não tem). Botões: *Allow for This Session*, *Allow Once*, *Deny*; fechar = negar.
- **Elicitation**: Claude Code 2.1.346 (protocolo 2025-11-25) e Codex 0.169.0 (protocolo 2025-06-18) declaram suporte → a pergunta de permissão aparece no próprio chat; o diálogo fica como reserva.
- Registro de sessões em `~/.var/app/io.github.ronaldomafra.DevNotes/cache/dev-notes/mcp.log` (cliente, protocolo, elicitation).
- Registrado nos agentes: `claude mcp add --scope user dev-notes -- flatpak run --command=devnotes-mcp io.github.ronaldomafra.DevNotes` e `codex mcp add dev-notes -- …` (mesmo comando).
- O código do esquema `devnotes://` saiu de `diagram_editor_window.vala` para `src/ui/diagram/editor_scheme.vala`, usado pelo app e pelo MCP.
- Armadilhas: `params` é palavra reservada em Vala; campos estáticos de classe só são criados quando existe uma instância (listas estáticas usadas por métodos estáticos precisam ser criadas no primeiro uso); o objeto `Server` precisa viver o processo todo.

## 9. Resultados da fase 1 (2026-12-14)

- Ferramentas novas: `list_notes`, `search_notes`, `create_notebook`, `create_folder`, `create_note`, `update_note`
  (`replace`/`append`/`prepend`, com `revision`), `add_mermaid` (no fim da nota ou no fim da seção de um título) e
  `delete_note` (vai para a lixeira do app).
- Notebook externo: toda escrita pede permissão (§5). Negar ou recusar não altera nada; "uma vez" pergunta de novo na
  próxima; "nesta sessão" não pergunta mais para aquela pasta. A nota é relida depois da resposta: se mudou enquanto o
  usuário decidia, a alteração é recusada.
- `tools/mcp-test.sh`: 53 verificações (o cliente de teste responde às perguntas de permissão).
- Testes isolados: `DEVNOTES_NOTES_DIR` (notas e lixeira), `DEVNOTES_CONFIG_HOME` e `DEVNOTES_CACHE_HOME`.
  O Flatpak sempre impõe `XDG_CONFIG_HOME`/`XDG_CACHE_HOME`, então `--env=XDG_…` não funciona dentro do sandbox.
- Achado no app (antigo): um `icon_type` inválido em `external-notebooks.ini` derruba o app
  (`NotebookIconType.from_string` cai em `assert_not_reached`).

## 10. Resultados da fase 2 — pastas vinculadas no app (2026-12-14)

- `lib/linked_folders.vala`: registro em `config/dev-notes/linked-folders.ini` (grupos `link-N`: notebook, nome,
  origem, extensões, exclusões). A origem não é tocada para registrar.
- O `LocalNotebook` lê a origem ao vivo: só os tipos do filtro, sem pastas ocultas nem as excluídas, sem seguir links
  simbólicos, e só pastas que têm notas. O app vigia as pastas da origem e o próprio `linked-folders.ini`
  (um vínculo feito pelo MCP aparece sozinho no app aberto).
- Interface: menu do notebook → **Vincular pasta…**; ícone de vínculo na barra lateral e na visão geral; menu da pasta
  sem Renomear/Lixeira e com **Desvincular pasta…**; nota vinculada abre com faixa "somente leitura" e botão
  **Permitir edição** (vale para a pasta até o app fechar). Enquanto travada: sem digitação, sem barra de formatação,
  sem diagramas novos, e salvar não grava. Criar, renomear, apagar e criar pasta dentro do vínculo pedem a mesma
  permissão. Notas não entram nem saem de um vínculo (mover é recusado). Apagar nota vinculada vai para a lixeira do sistema.
- Renomear ou apagar o notebook atualiza ou remove os vínculos dele.
- Vários vínculos no mesmo notebook (autoteste pela interface). Uma pasta que **contém** o notebook pode ser
  vinculada (a leitura pula a pasta do próprio notebook); antes era recusada com "A notebook can't link its own
  folder", o que no teste do usuário pareceu "não deixa criar mais de um link". Pasta do notebook ou dentro dele
  continua recusada (já faz parte dele).
- **Apelido** (pedido no teste do usuário): ao vincular, o app pede o nome da pasta no notebook (sugere o nome da
  origem); **Rename…** na raiz do vínculo troca só esse nome (`LinkedFolders.rename`). No MCP: `name` do `link_folder`
  e `rename_linked_folder`.
- Vale também para notebooks externos (o vínculo não grava nada na pasta do notebook). Primeira versão escondia a
  opção neles, e quem só tinha um notebook externo não conseguia vincular — corrigido no teste do usuário.
- Autoteste: +16 verificações (filtro, nada copiado, leitura ao vivo, somente leitura não grava — conferido pelo
  conteúdo de todos os arquivos da origem —, edição permitida grava no lugar, desvincular mantém os arquivos).
- Corrigido junto: o autoteste do app agora isola configuração, dados e cache na pasta do teste (o Flatpak ignorava
  `--env=XDG_…`, e o teste gravava `overview-layout.ini` na configuração real).
- Ainda não feito: aviso específico quando a origem some (hoje a pasta só some da lista) e "reapontar" a origem.

## 11. Resultados das fases 3 e 4 — MCP (2026-12-14)

- Fase 3: `scan_folder`, `read_file`, `link_folder` (cria o notebook se faltar; recusa notebook externo e vínculo
  repetido) e `unlink_folder`. `list_notebooks`/`list_notes` mostram os vínculos e se cada nota pode ser alterada.
  Qualquer escrita dentro de um vínculo pede permissão (chave = pasta de origem), como nos notebooks externos.
- Fase 4: `create_diagram`, `convert_mermaid_block`, `read_diagram`, `update_diagram`, usando o draw.io embutido
  fora da tela (~2 s no primeiro diagrama, ~0,1 s nos seguintes). Mesmo formato e nomes do app
  (`assets/<nota>-diagrama-N.drawio.svg`, modelo sem compressão no SVG). `read_diagram` lê também os rótulos de
  formas importadas do Mermaid (`<UserObject label=…>`).
- `tools/mcp-test.sh`: 95 verificações passando, mais as duas provas (draw.io e diálogo).

- Correção depois da 1.1.0 (achada ao gerar as capturas do README): fora da tela a página do draw.io mede 0×0, o
  draw.io ajustava o zoom a isso (escala 0,01) e as setas com pontos de dobra — todas as que vêm do Mermaid — saíam
  do SVG exportado. O renderizador volta o zoom para 100% antes de exportar; `tools/mcp-test.sh` confere que as
  setas estão desenhadas (101 verificações).
