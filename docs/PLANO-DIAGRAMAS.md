# Plano — editor de diagramas (estilo draw.io) e desenho livre (estilo Excalidraw)

Situação: **fase 0 (prova de conceito) concluída em 2026-12-13** — resultado na seção 8. Decisões na seção 6. Itens 7 e 8 do [BACKLOG](BACKLOG.md).

## 1. O que se quer (referências do usuário)

**app.diagrams.net (draw.io)** — para diagramas, a partir do Mermaid:
- paleta de formas à esquerda (básicas, fluxograma, UML, nuvem…), arrastar para a área;
- área com grade, zoom e guias de alinhamento;
- ligar formas pelos **pontos de conexão**; setas com dobras (waypoints), rótulos e estilos;
- painel de formatação à direita (preenchimento, linha, texto, tamanho, posição);
- posição livre de cada elemento (não é layout automático).

**Excalidraw** — para desenho e anotações (sketchnote):
- caneta livre, formas, setas que se prendem às formas, texto, cores;
- traço "à mão" (pode ser deixado limpo);
- converte Mermaid em desenho editável (`@excalidraw/mermaid-to-excalidraw`).

## 2. É possível? Sim — com uma restrição do Mermaid

O Mermaid **não guarda posições**: quem decide onde fica cada caixa é o layout automático dele.
Por isso "Mermaid + posição livre estilo draw.io" só existe de duas formas:

1. **Conversão de mão única:** o bloco Mermaid vira um diagrama draw.io (ou Excalidraw) e, a partir daí,
   o desenho é a versão "oficial". Não volta a ser Mermaid.
2. **Mermaid como estrutura + layout guardado à parte** (comentário `%%` no bloco): edição livre só dentro
   do Dev Notes; GitHub, VS Code e o próprio Mermaid continuam com o layout automático.

## 3. Opções para o editor estilo draw.io

| | A. Embutir o draw.io | B. Editor próprio com maxGraph | C. Excalidraw para tudo |
|---|---|---|---|
| O que é | O próprio editor web do draw.io (jgraph/drawio, **Apache-2.0**), offline num WebView | maxGraph (Apache-2.0), o sucessor aberto do mxGraph — o motor do draw.io | Excalidraw (MIT) também para diagramas |
| Fica igual à referência | **Sim**, é o próprio draw.io | Interações iguais (pontos de conexão, dobras); paleta e painéis feitos por nós | Não: outra interface, sem bibliotecas de formas do draw.io |
| Mermaid | Importa Mermaid (menu Inserir › Mermaid / `load` no modo embed); **mão única** | Ida e volta para fluxogramas (posições no `%%`) | Importa Mermaid; mão única |
| Arquivo | `.drawio.svg` (SVG com o diagrama dentro) | Mermaid + `%%` ou `.drawio.svg` | `.excalidraw.svg` |
| Peso no app | ~55 MB compactado, ~150 MB instalado | Poucos MB | ~5–15 MB (estimado) |
| Trabalho | Menor (integração) | **Grande** (construir um mini draw.io) | Médio |

**Recomendação:** **A (draw.io embutido) para diagramas + Excalidraw para desenho livre.** É exatamente o
que as referências mostram e o trabalho é de integração, não de reconstruir um editor. B só vale se o
tamanho do app for um problema ou se a ida-e-volta com Mermaid for indispensável.

## 4. Como ficaria (com a recomendação)

### Arquivos — abertos também por outros programas
- Desenhos ficam ao lado da nota, em `assets/` (o mesmo lugar das imagens inseridas):
  `assets/<nota>-diagrama-1.drawio.svg`, `assets/<nota>-desenho-1.excalidraw.svg`.
- Os dois formatos são **SVG editáveis**: o arquivo é uma imagem comum (GitHub e qualquer visualizador
  mostram) e guarda dentro dele o desenho editável. Abrem no draw.io desktop, em excalidraw.com e no
  VS Code (extensão *Draw.io Integration*, que edita `.drawio.svg` e `.excalidraw.svg`).
- Na nota entra um link de imagem Markdown: `![Diagrama](assets/…drawio.svg)`.

### Onde aparece e como se abre
- **Hoje o editor não mostra imagens dentro da nota** (só o link). O painel lateral de pré-visualização
  (hoje só Mermaid) passa a mostrar também as imagens da nota — inclusive esses desenhos.
- Entradas:
  - no painel, em cada diagrama Mermaid: **"Editar no estilo draw.io"** (converte e abre o editor);
  - na barra de ferramentas: **"Novo diagrama"** e **"Novo desenho"**;
  - clicar num `.drawio.svg` / `.excalidraw.svg` no painel abre o editor certo;
  - na visão geral do notebook, cards de desenho com miniatura (opcional, fase final).
- O editor abre numa **janela grande própria** (decidido), com Salvar/Fechar e salvamento automático;
  tema claro/escuro igual ao do app.

### Por dentro
- Mesmo esquema que já funciona no Mermaid: WebKitGTK com sessão efêmera, sem rede, arquivos do app
  carregados localmente.
- draw.io: modo *embed* (`embed=1`, `proto=json`) — o app manda `load` (XML ou Mermaid) e recebe
  `save`/`export` por mensagens; modo offline para não buscar nada na internet.
- Excalidraw: o pacote é React; é preciso um passo de build (uma vez) que gera um bundle estático,
  guardado no projeto como o `mermaid.min.js`; fontes do traço à mão incluídas (offline).

## 5. Fases

| Fase | Entrega | Como validar |
|---|---|---|
| **0. Prova de conceito** | draw.io **enxuto** offline abrindo no WebView do app (Flatpak); importar um Mermaid; lápis e texto; salvar `.drawio.svg` | Medir tamanho real (completo × enxuto), desempenho, qualidade da importação Mermaid por tipo (formas editáveis ou imagem?) |
| 1. Painel mostra imagens | Pré-visualização renderiza imagens da nota; clique abre o editor | Autoteste + capturas |
| 2. Editor draw.io | Botão "Editar" no Mermaid → converte → salva imagem + bloco `mermaid-original`; editar existente; "Reimportar do Mermaid original"; novo diagrama | Autoteste: converter, alterar, salvar, reabrir, reimportar; arquivo abre em outro programa |
| 3. Excalidraw | Novo desenho, editar, (opcional) Mermaid → desenho | Idem |
| 4. Acabamento | Atalhos, tema, miniaturas na visão geral, traduções | — |

## 6. Decisões

### Tomadas (2026-12-13)

**1. Fluxo Mermaid → draw.io (definido pelo usuário)**
- Nota com bloco ` ```mermaid ` continua sendo mostrada como Mermaid normalmente.
- Na visualização do diagrama (painel lateral) há um botão **"Editar"**.
- Ao editar, o Mermaid é convertido para draw.io e o usuário edita livremente com as ferramentas do
  draw.io: formas, setas, **lápis (mão livre)**, texto, notas adesivas, destaques.
- Ao salvar, o desenho vira a forma de **visualizar** o diagrama no arquivo (imagem `.drawio.svg`).
- **Depois de editado, o Mermaid deixa de ser o diagrama**: o código fica no arquivo **só como backup /
  referência**, não é mais renderizado.
- Ao abrir o editor de novo, há a opção **"Reimportar do Mermaid original"** (substitui o desenho pelo que o
  código gera — as edições/anotações são perdidas, com confirmação). Dá para ajustar o código do backup antes
  de reimportar.
- Não há volta draw.io → Mermaid (o Mermaid não guarda posições, traços de lápis, notas, cores).

Formato proposto na nota (a confirmar na implementação):

````markdown
![Diagrama](assets/minha-nota-diagrama-1.drawio.svg)

```mermaid-original drawio=assets/minha-nota-diagrama-1.drawio.svg
flowchart TD
  A[Início] --> B{Ok?}
```
````

- A imagem é o diagrama (GitHub, VS Code e qualquer visualizador mostram).
- O bloco `mermaid-original` não é renderizado por ninguém (nem pelo Dev Notes, nem pelo GitHub): aparece
  como código, servindo de referência. O `drawio=…` liga o backup ao desenho — é por ele que o editor
  oferece "Reimportar".
- No painel do Dev Notes o bloco de backup aparece como um selo discreto ("Mermaid original — backup"),
  não como diagrama.

**2. draw.io embutido em versão enxuta (opção B de tamanho)**
- O editor web do draw.io vai dentro do app, funcionando offline, mas **só com o necessário**:
  - mantém: editor (`js/` principal), estilos, imagens da interface, bibliotecas de formas comuns
    (básicas, fluxograma, setas, UML, ER, rede/nuvem básica), conversão de Mermaid, tradução `en` + `pt-br`;
  - remove: modelos prontos (templates), outros idiomas, MathJax (fórmulas), plugins, partes do servidor
    Java (`WEB-INF`, servlets de exportação), integrações online (Google Drive, OneDrive, GitHub…), PWA/
    service worker, bibliotecas de formas pouco usadas.
- Meta: **~40–60 MB instalado** (estimativa; medir na fase 0) contra ~150 MB do pacote completo.
- A versão enxuta fica **guardada no repositório** (`web/drawio/`), gerada por `tools/update-drawio.sh`
  (baixa a versão escolhida, enxuga, confere a lista de remoção) — ver item 5.
- Manter `LICENSE`/`NOTICE` do draw.io (Apache-2.0); na interface chamar de "Editor de diagramas".

**3. Editor em janela própria** (2026-12-13): abre numa janela separada, grande, com Salvar/Fechar; a nota
continua aberta na janela principal.

**4. Desenhos em `assets/`** (2026-12-13): `assets/<nota>-diagrama-N.drawio.svg` (e
`assets/<nota>-desenho-N.excalidraw.svg`), mesmo lugar das imagens inseridas.

**5. Tudo embutido no próprio repositório, sem internet** (2026-12-13): sem repositório separado, sem
download na montagem nem no uso. Mesmo modelo do `src/mermaid/mermaid.min.js`, que já vai no projeto.
- `web/drawio/` — draw.io enxuto, já pronto (arquivos estáticos guardados no git).
- `web/excalidraw/` — Excalidraw: o código-fonte da nossa página (`src/`, `package.json` com versão fixa) +
  o pacote compilado (`dist/`, com as fontes do traço à mão) guardados no git. Usa o Excalidraw pela API
  (MIT), sem fork.
- `tools/update-drawio.sh <versão>` e `tools/build-excalidraw.sh` — só o desenvolvedor roda, e só quando
  quiser atualizar a versão (aí sim precisa de internet). Montar o Flatpak e usar o app: 100% offline.
- Instalados em `/app/share/dev-notes/{drawio,excalidraw}` e servidos ao WebView por um esquema próprio
  (`devnotes://`), pois o WebKit não carrega `resource://`; os editores rodam com rede desligada
  (draw.io `offline=1&stealth=1`; Excalidraw com `EXCALIDRAW_ASSET_PATH` local e colaboração removida).
- Custo: o repositório cresce ~50–80 MB na primeira vez e a cada atualização de versão (o git guarda o
  histórico). Atualizar raramente.

## 7. Riscos e cuidados

- **Compatibilidade:** o draw.io suporta Safari, que usa o mesmo motor (WebKit) — risco baixo, validar na fase 0.
- **Tamanho do app:** o draw.io completo é grande; dá para remover partes não usadas (idiomas, exemplos) depois de medir.
- **Offline de verdade:** garantir que nenhum dos dois editores tente carregar fontes, plugins ou bibliotecas da internet.
- **Licenças:** draw.io Apache-2.0 (manter LICENSE/NOTICE), Excalidraw MIT. "draw.io" é marca da JGraph:
  não usar nome/logo de forma que sugira produto oficial (ex.: chamar de "Editor de diagramas").
- **Mão única:** deixar claro na interface que, depois de convertido, o diagrama não volta a ser Mermaid
  (o código vira backup; "Reimportar" descarta as edições).
- **Conversão Mermaid → draw.io:** alguns tipos de diagrama podem entrar como imagem única (não editável por
  dentro, só anotável por cima). Medir na fase 0 quais tipos viram formas editáveis.
- **Versão enxuta:** remover arquivo errado quebra o editor sem aviso; a fase 0 precisa de um teste que
  abre o editor, importa Mermaid, usa lápis/texto e salva, rodando contra a versão enxuta.

## 8. Resultado da fase 0 — prova de conceito (2026-12-13)

**Funciona, sem internet, dentro do app (Flatpak, que nem tem permissão de rede).** Autoteste: 72/72.

| Medida | Resultado |
|---|---|
| draw.io completo (v32.8.3) | 147 MB |
| **draw.io enxuto** (`web/drawio/`) | **30 MB** (406 arquivos) |
| **Excalidraw** 0.18.1 montado (`web/excalidraw/app/`) | **8,5 MB** (sem a fonte chinesa Xiaolai, 13 MB) |
| Total no app | ~38 MB |
| Abrir draw.io + importar Mermaid | ~1,7 s |
| Abrir Excalidraw | ~0,7–0,9 s |
| Arquivos pedidos pelos editores e ausentes no app | nenhum (no uso testado) |

Validado no autoteste (`src/selftest.vala`, `diagram_tests`):
- botão **"Edit"** no diagrama Mermaid do painel → abre o draw.io em janela própria;
- Mermaid (fluxograma) vira **formas editáveis** do draw.io (não imagem), com textos e ligações;
- salvar `.drawio.svg` (imagem + diagrama editável), com o diagrama **sem compressão** (legível, diff no git);
- reabrir o `.drawio.svg` restaura o diagrama;
- Excalidraw abre em pt-BR, fonte do traço à mão carregada do app, salvar `.excalidraw.svg`, reabrir restaura;
- "alterado" só quando o desenho muda (não ao rolar/zoom); fechar com alterações pergunta.

Como ficou no código:
- `web/drawio/` — gerado por `tools/update-drawio.sh` (lista do que entra; `PreConfig.js` desliga
  integrações online). `web/excalidraw/` — nossa página (`src/main.js`, Excalidraw pela API) e o resultado
  em `app/`, gerado por `tools/build-excalidraw.sh`. Instalados em `/app/share/dev-notes/web/`.
- `src/ui/diagram/diagram_editor_window.vala` — janela do editor + esquema `devnotes://` que entrega os
  arquivos ao WebView; navegação para fora bloqueada.
- `src/mermaid/drawio-host.html` — ponte app ↔ draw.io (modo embed).
- Entradas provisórias: menu principal → **New Diagram / New Drawing / Open Diagram or Drawing…**; botão
  **Edit** no painel Mermaid (salva o `.drawio.svg` em `assets/`, **ainda não altera a nota** — fase 2).

**Ajuste após o primeiro uso (2026-12-13):** o usuário não achou o lápis nem o texto solto ("esse é o
diferencial"). No layout clássico do draw.io o lápis é só um ícone pequeno na barra. Agora:
- padrão = layout **Quadro branco** do draw.io (`ui=simple`): barra no topo com Selecionar, Mão, **Texto**,
  Retângulo, Formas, **Desenho à mão livre** (pincel/caneta, espessura, cor) e Inserir; biblioteca de formas
  continua à esquerda;
- botão **Aparência** no cabeçalho da janela: Quadro branco · Clássico · Esboço (traço à mão); troca na hora
  mantendo o desenho e as alterações não salvas; a escolha fica salva (`diagram-editor-ui`);
- alterações agora detectadas direto no modelo do diagrama (o evento do draw.io não vinha para diagramas
  convertidos de Mermaid → fechar sem salvar não avisava);
- aviso "sair da página?" do draw.io respondido pelo app (travava a troca de aparência).
Autoteste: 80/80 — inclui traço de lápis com eventos de ponteiro reais, texto solto, troca de aparência e
reabrir o arquivo com o traço e o texto.

Pendências observadas para as próximas fases:
- "Mais formas" do draw.io: as miniaturas (`images/sidebar-*`) e ícones de bibliotecas (`img/lib`) ficaram
  de fora; limitar a lista de bibliotecas oferecidas ou incluir só as usadas (+ alguns MB).
- Esconder o ícone do GitHub no rodapé do draw.io (o clique já é bloqueado).
- Excalidraw: texto criado pela API apareceu com fonte padrão na captura; conferir com o uso normal (ferramenta de texto).
- Conversão de outros tipos de Mermaid (sequência, classes, ER…) — só fluxograma foi testado.
- `web/excalidraw/dist/` é uma saída antiga (nomes com hash), ignorada pelo git; pode ser apagada.
