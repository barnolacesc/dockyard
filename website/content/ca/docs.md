---
title: Docs
translationKey: docs
hideInstall: true
layout: docs
---

## Primeres passes {#getting-started}

Estem al 2026. Construïm sobre tmux (2007), git worktrees (2015), terminals (1978, l'era del VT100, quan fins i tot en [Francesc](https://github.com/barnolacesc) era només un projecte de futur), i renderitzat per GPU (gràcies [Mitchell](https://mitchellh.com) per [Ghostty](https://ghostty.org)). Eines velles, trucs nous.

Necessites dues coses: un Mac i la vaga sensació que el teu flux de treball podria ser millor.

```
brew install --cask barnolacesc/tap/dockyard
```

<a href="https://github.com/barnolacesc/dockyard/releases/latest/download/Dockyard.dmg" class="docs-download"><svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg> Download DMG</a>

Dockyard funciona millor quan tens instal·lat el següent (t'avisarà si falta alguna cosa):

- **[Claude Code](https://docs.anthropic.com/en/docs/claude-code/overview)**, **[Codex](https://developers.openai.com/codex)**, **OpenCode**, **Antigravity CLI** o **[Pi](https://pi.dev)** — tria l’agent de codi que vulguis utilitzar
- **git** — probablement ja el tens
- **[gh](https://cli.github.com/)** — GitHub CLI, per a l'estat de PRs i quick actions
- **[tmux](https://github.com/tmux/tmux)** — opcional, permet persistència de sessions

#### Els teus primers 30 segons {#your-first-30-seconds}

1. Obre Dockyard
2. Arrossega un repositori git cap al sidebar (o fes clic a **+** per triar-ne un)
3. Prem **⌘N** per crear un workstream
4. Ja està. Ja estàs programant amb IA.

No cal cap fitxer de configuració. Dockyard detecta automàticament la teva configuració de git, les eines instal·lades i les connexions amb GitHub.

---

## Conceptes clau {#core-concepts}

Les tres coses amb les quals interactuaràs cada dia.

### Projectes {#projects}

Un projecte és un repositori git. Arrossega un directori al sidebar o fes clic al botó **+**. Dockyard comprova si és un repositori git (i t'ofereix inicialitzar-ne un si no ho és).

La vista general del projecte mostra informació del repositori, detalls de GitHub (estrelles, forks, issues obertes), fins a 5 PRs recents, i documentació markdown detectada automàticament del teu repositori.

Els projectes s'ordenen per **Recent** (última activitat) per defecte. Canvia a **A-Z** si ets d'aquest tipus de persona.

Fes clic dret sobre un projecte al sidebar per accés ràpid: **Reveal in Finder**, **Open in External Terminal**, **Open on GitHub**, o **Remove** (els fitxers es queden al disc, no som monstres).

### Workstreams {#workstreams}

Un workstream és on passa la feina. Cadascun té el seu propi git worktree, branch, terminal, coding agent, i navegador. Estan completament aïllats entre si.

**⌘N** crea un workstream nou. Entre bastidors:

1. Descarrega l'última branch per defecte des de l'origin
2. Crea un git worktree amb una branch nova (amb el prefix de branch configurat, per defecte: `dy`)
3. Fa symlink de `.env` i `.env.local` des del repositori principal (si està activat)
4. Executa el setup script (si està configurat)
5. Llança el coding agent

La interfície apareix a l'instant, la creació del worktree passa en segon pla.

#### Workstream tabs {#workstream-tabs}

- **Info** — nom de branch, estat de PR, documentació del projecte
- **Agent** (⌘Return) — la teva sessió de Claude Code
- **Environment** — controls de setup i run script
- **Terminal** (⌘T) — terminal tabs addicionals, tants com vulguis
- **Navegador** (⌘B) — navegador integrat amb detecció automàtica de port
- **Editor** (⌘O) — obre l'editor de terminal configurat (com Neovim) en una pestanya de terminal

#### Branch auto-rename {#branch-auto-rename}

Amb **Auto-rename branch** activat a la configuració, el coding agent canvia automàticament el nom de la teva branch per coincidir amb la teva tasca actual basat en els teus prompts. Així `dy/coral-tidal-reef` es converteix en `dy/fix-login-timeout`.

#### Eliminar vs. purgar {#removing-vs-purging}

- **Remove** — mata terminals i agent, però el worktree es queda al disc
- **Purge** — elimina permanentment el worktree i la branch (demana confirmació si hi ha canvis sense commit)

Quan un PR es fusiona, Dockyard mostra un badge "Purge" perquè sàpigues que pots netejar tranquil·lament.

### El Coding Agent {#the-coding-agent}

La pestanya Coding Agent executa Claude Code, Codex, OpenCode, Antigravity CLI o Pi en un terminal integrat. Tria el CLI a la configuració.

#### Configuració de l'agent {#agent-settings}

- **Bypass permission prompts** — salta els diàlegs de confirmació. Útil si confies en el teu agent (i vius perillosament).
- **Mode Tmux** — manté els agents de codi, els terminals de projecte i les pestanyes flotants en marxa durant les actualitzacions. Activa’l abans d’obrir-los. Dockyard es reconnecta automàticament, fins i tot si el terminal flotant estava minimitzat. No s’aplica a les pestanyes de terminal dels fluxos de treball. Requereix tmux. Les sessions s’acaben si reinicies el Mac.
- **Auto-rename branch** — permet que l'agent canviï el nom de la branch per coincidir amb la tasca.
- **Agent Teams** — coordinació multi-agent experimental, cortesia de Claude Code. Confiem en Anthropic, oi?

#### Quick actions {#quick-actions}

Les quick actions executen tasques puntuals amb el CLI de codi des del sidebar:

- **Commit** — prepara i fa commit amb un missatge generat per IA
- **Push** — fa push de la branch actual a l'origin
- **Create PR** — crea una pull request amb títol i descripció generats per IA
- **Close PR** — tanca la PR

S'executen en segon pla amb el CLI seleccionat quan és compatible. Activa **Quick action debug mode** a la configuració si vols saber com es fa l'embotit. Confia en nosaltres, en [Francesc](https://github.com/barnolacesc) va passar més temps del que pot admetre depurant comportaments estranys allà dins.

---

## El teu espai de treball {#your-workspace}

Terminals, navegadors, i dreceres, les eines dins de cada workstream.

### Terminals {#terminals}

Els terminals es renderitzen per GPU via [Ghostty](https://ghostty.org). Són ràpids.

- **⌘T** — nou terminal tab
- **⌘W** — tanca tab (o Ctrl+D per sortir del shell)
- **⌘1** — Info, **⌘2** — Coding Agent, **⌘3-9** — canvia entre tabs
- **⌘Shift+[** / **⌘Shift+]** — cicla entre tabs

Pots arrossegar fitxers i text sobre el terminal. Perquè de vegades el ratolí està bé, la veritat.

**⌘Option+T** obre el directori del workstream a la teva aplicació de terminal externa preferida.

### El navegador {#the-browser}

Cada workstream pot tenir pestanyes de navegador (⌘B). El navegador és integrat, no cal canviar de finestra.

#### Port detection {#port-detection}

Quan el teu run script inicia un servidor de desenvolupament, Dockyard detecta automàticament el port en escolta i hi navega el navegador. No cal configurar res. El llançador `dy-run` monitoritza l'arbre de processos per trobar listeners TCP.

#### Navegació {#navigation}

- **⌘L** — focus a la barra d'adreces
- **⌘Option+B** — obre la URL actual al teu navegador extern
- **⌘Click** — obre els enllaços al teu navegador extern

El navegador mostra una pàgina d'error de connexió amb un botó de reintentar si el servidor encara no està llest. Navegarà automàticament quan es detecti el port.

#### Barra flotant d’Atenció {#attention-browser}

A **Atenció**, tria **Obre Brave** (o el nom del teu navegador) per fer servir el navegador habitual amb les sessions i les extensions que ja hi tens. La fletxa del costat obre un menú amb dreceres a YouTube i X. Tria **Navegador** en aquest menú per canviar el navegador només per a Atenció. Per defecte s’utilitza el del sistema.

Si ja tens la finestra oberta, tria directament **Barra flotant**. Arrossega-la on vulguis. Només hi apareixen els workstreams que esperen una resposta. Tria’n un per llegir el terminal en directe i escriure-hi una resposta o seleccionar una opció. Quan l’agent reprèn la feina, la previsualització es plega. **Obre el flux de treball** et torna a Dockyard. Tancar la barra deixa el navegador obert.

### Dreceres de teclat {#keyboard-shortcuts}

Dockyard prioritza el teclat. Aquí tens tot.

#### Global {#global}

| Drecera | Acció |
|----------|--------|
| ⌘N | Nou workstream (o projecte, si no n'hi ha cap) |
| ⌘Shift+N | Nou projecte |
| ⌘, | Configuració |
| ⌘/ | Ajuda |
| ⌘Option+S | Commuta barra lateral |
| ⌘Option+. | Commuta l'amplada de la barra lateral |

#### Workstream {#workstream}

| Drecera | Acció |
|----------|--------|
| ⌘1 | Info |
| ⌘2 | Coding Agent |
| ⌘3-9 | Canvia de tab |
| ⌘Shift+[ | Tab anterior |
| ⌘Shift+] | Tab següent |
| ⌘Return | Focus Coding Agent |
| ⌘T | Nou Terminal |
| ⌘B | Nou navegador |
| ⌘O | Nou Editor |
| ⌘W | Tanca tab |
| ⌘Shift+W | Arxiva workstream |
| ⌘L | Barra d'adreces (navegador) |
| ⌘Shift+M | Commuta la versió mòbil (navegador) |
| ⌘Shift+Return | Inicia/reinicia run |

#### Navegació {#navigation-1}

| Drecera | Acció |
|----------|--------|
| ⌘[ | Workstream anterior |
| ⌘] | Workstream següent |
| ⌘↑ | Projecte anterior |
| ⌘↓ | Projecte següent |
| ⌘0 | Torna al projecte |
| ⌘Option+B | Obre al navegador extern |
| ⌘Option+T | Obre al terminal extern |

---

## Configuració {#configuration}

Com automatitzar les parts avorrides.

### Scripts i cicle de vida {#scripts--lifecycle}

Posa un `.dockyard.json` a l'arrel del teu projecte per automatitzar el cicle de vida dels workstreams.

```json
{
  "setup": "npm install",
  "run": "PORT=$DY_PORT npm run dev",
  "teardown": "docker-compose down"
}
```

| Hook | Quan s'executa |
|------|-------------|
| `setup` | Un cop, quan es crea un workstream. Instal·la dependències, executa migracions, el que sigui. |
| `run` | Sota demanda des del tab Environment. Embolcallat amb `dy-run` per a port detection. |
| `teardown` | Quan un workstream s'arxiva o es purga. Atura contenidors, neteja. |

Tots els camps són opcionals. Els scripts s'executen al directori del workstream usant el teu shell de login. Sí, fins i tot [fish](https://github.com/barnolacesc/dockyard/pull/324). No preguntis quant de temps va costar.

Dockyard també llegeix `.emdash.json`, `conductor.json` i `.superset/config.json` si `.dockyard.json` no existeix. Perquè la compatibilitat és de bona educació. (Hora d'un [estàndard](https://xkcd.com/927/)?) Quan s'usa una configuració de compatibilitat, Dockyard injecta variables d'entorn de compatibilitat perquè els scripts funcionin sense modificació (p. ex. `CONDUCTOR_PORT`, `EMDASH_PORT`, `SUPERSET_PORT_BASE`).

#### El tab Environment {#the-environment-tab}

Disposició en panell dividit: **Setup** a l'esquerra, **Run** a la dreta.

- **⌘Shift+Return** — inicia/reinicia el run script

### Variables d'entorn {#environment-variables}

Cada terminal, setup script, i comanda run d'un workstream té aquestes variables:

| Variable | Què és | Exemple |
|----------|-----------|---------|
| `DY_PROJECT` | Nom del projecte | `my-app` |
| `DY_WORKSTREAM` | Nom del workstream | `coral-tidal-reef` |
| `DY_PROJECT_DIR` | Ruta del repositori principal | `/Users/you/my-app` |
| `DY_WORKTREE_DIR` | Ruta del worktree | `~/.dockyard/worktrees/my-app/coral-tidal-reef` |
| `DY_PORT` | Port determinista (40001-49999) | `42847` |
| `DY_DEFAULT_BRANCH` | Branca per defecte (main, master, etc.) | `main` |

#### Sobre DY_PORT {#about-dy_port}

Cada workstream obté un port determinista basat en un hash de la ruta del worktree. Mateix workstream, mateix port, sempre. Sense conflictes de port entre workstreams. Usa'l al teu run script: `PORT=$DY_PORT npm run dev`. Si el teu rotllo és executar milers de workstreams simultàniament, potser et trobes una col·lisió 🎲 però amb sort et quedes sense memòria abans.

#### .env symlink {#env-symlink}

Quan està activat (Settings > General), Dockyard fa symlink de `.env` i `.env.local` des del teu repositori principal a cada worktree. Així els teus secrets et segueixen sense haver de copiar i enganxar.

### Configuració {#settings}

Obre amb **⌘,** o fes clic a la icona d'engranatge.

#### General {#general}

- **Base directory** — ubicació per defecte per a nous projectes
- **Branch prefix** — prefix per a les branches dels workstreams (per defecte: `dy`)
- **Symlink .env files** — symlink automàtic de `.env` i `.env.local` als worktrees
- **Theme** — Sistema, Clar, o Fosc
- **Language** — Per defecte del sistema, anglès o català
- **Confirm before quitting** — pregunta abans de tancar amb workstreams actius
- **Launch at login** — inicia Dockyard en arrencar

#### Coding Agent {#coding-agent}

- **Bypass permission prompts** — desactiva la confirmació per accions de l'agent
- **Agent Teams** — mode multi-agent experimental
- **Auto-rename branch** — l'agent canvia automàticament el nom de la branch basat en la intenció
- **Tmux mode** — persistència de sessions via tmux

#### Apps {#apps}

- **External Terminal** — quina aplicació de terminal obrir amb ⌘Option+T
- **External Browser** — quin navegador per a ⌘Option+B i ⌘Click

#### Avançat {#advanced}

- **Detailed logging** — registra la sortida dels scripts per a depuració
- **Quick action debug mode** — mostra la sortida en brut de les quick actions
- **Bleeding edge updates** — opta per builds de pre-llançament
- **Clear project list** — opció nuclear, elimina tots els projectes del sidebar

---

## Integracions {#integrations}

Connectant Dockyard amb tot el demés.

### CLI {#cli}

Instal·la la comanda `dy` des de Settings > Environment > Install CLI. Després:

```
dy /path/to/your/project
```

Obre el directori a Dockyard. Això és tot el que fa, i és tot el que necessita fer.

### GitHub {#github}

Requereix el [gh CLI](https://cli.github.com/) amb autenticació (`gh auth login`).

- **Vista de projecte** — info del repositori, descripció, estrelles, forks, issues obertes, PRs recents
- **Workstream sidebar** — número de PR, títol, i estat (obert/fusionat/tancat) per branch
- **Detecció de merge** — mostra el badge "Purge" quan la PR d'una branch s'ha fusionat

#### Quick actions {#quick-actions-1}

Des del sidebar, executa operacions d'un sol clic: **Create PR** (títol i descripció generats per IA), **Push** (a l'origin amb `-u`), o **Close PR** (tanca amb un comentari). Perquè si estàs cansat d'escriure "ara fes commit, push, i obre una PR" a Claude per centèsima vegada, no ets l'únic.

### Mobile Companion {#mobile-companion}

Monitoritza i guia els teus agents de codi des del telèfon o la tauleta per Wi-Fi local o Tailscale.

- **Vinculació instantània**: Obre **Dockyard > Mobile Companion...** per veure un codi QR. Escaneja'l amb el mòbil per obrir la PWA i toca **Afegeix a la pantalla d'inici** a Safari o Chrome per gaudir d'una aplicació mòbil a pantalla completa.
- Toca un flux de treball actiu per obrir el **Terminal**. Pots ajustar els salts de línia i la mida del text. A **Ordres** veuràs primer les ordres més recents que s’han detectat al terminal. Si no se’n reconeix cap, hi veuràs les últimes línies de sortida. Desplega **Canvis i activitat** per consultar els canvis de Git i la cronologia.
- **Pujada d'imatges i enganxat des del porta-retalls**: Toca la icona de la càmera o enganxa captures de pantalla directament al quadre d'indicacions. La PWA optimitza automàticament les imatges d'alta resolució, les puja al teu Mac i insereix la ruta local perquè el teu agent pugui inspeccionar dissenys o captures.
- Obre el menú lateral per canviar de flux de treball o arxivar-ne un. Quan en creïs un, pots mantenir la configuració del Mac o triar un **Agent de codi** instal·lat i un **Model**. Tria un dels models suggerits o escriu un identificador compatible amb l’agent. La tria es desa per a aquest flux de treball.
- **Privat i local**: El servidor s'executa localment al teu Mac amb autenticació per testimoni i validacions d'origen estrictes.

#### Notificacions a l’iPhone {#iphone-notifications}

1. Al Mac, activa el **Company mòbil** i l’enviament de notificacions als telèfons vinculats. Configura un servidor intermediari HTTPS privat per a l’arrel del Companion i el WebSocket. Si tots dos dispositius fan servir Tailscale i el Companion utilitza el port per defecte, pots executar `tailscale serve 7890` amb [Tailscale Serve](https://tailscale.com/docs/reference/tailscale-cli/serve). Deixa’l en marxa i enganxa l’adreça HTTPS a **Configuració → Company mòbil → URL base personalitzat**. Amb l’adreça HTTP de la xarxa Wi-Fi o de Tailscale no es poden activar els avisos a l’iPhone.
2. Amb l’iOS 16.4 o posterior, obre l’enllaç del codi QR nou al Safari i toca **Comparteix → Afegeix a la pantalla d’inici**. Si apareix l’opció **Obre com a app web**, deixa-la activada. Obre el Dockyard des de la icona i introdueix el codi de vinculació del Mac si te’l demana.
3. Toca la campana de la llista de tasques, tria **Activa les notificacions** i dona-hi permís. Toca **Envia una prova** per comprovar aquest iPhone. Des del Mac pots enviar una prova a tots els dispositius subscrits, fins i tot si estan bloquejats.

Mantén el Dockyard i el servidor del company mòbil en marxa. Apple lliura els avisos xifrats encara que l’app web estigui tancada. Toca un avís per obrir el flux de treball corresponent. Si el servei accepta la prova però no reps cap avís, comprova **Configuració → Notificacions** i els modes de concentració de l’iPhone. Els fluxos silenciats no envien avisos. Si canvies el testimoni de vinculació o esborres les subscripcions, hauràs de tornar a activar les notificacions.

### Actualitzacions {#updates}

Dockyard mostra un badge al sidebar quan hi ha una versió més nova disponible. També pots comprovar-ho manualment des de **Dockyard > Check for Updates...**

**Usuaris de Homebrew:**

```
brew upgrade dockyard
```

**Usuaris de DMG:** les actualitzacions es gestionen automàticament via [Sparkle](https://sparkle-project.org). Comprova manualment des del menú: **Dockyard > Check for Updates...**

Activa **Bleeding edge updates** a Settings > Advanced per a builds de pre-llançament. Per als que els agrada viure al límit i enviar informes d'errors.

---

## Funcionalitats Enterprise 😉 {#enterprise-features-}

### Editor de codi {#code-editor}

Hi ha un editor integrat (⌘O) per consultar fitxers i fer petits canvis. La intenció és que facis servir les eines que ja t'agraden: [Zed](https://zed.dev), [VS Code](https://code.visualstudio.com), el que sigui. Dockyard et dóna un coding agent, un navegador, i un worktree. A més, qui escriu codi avui en dia?

### Visor de merge {#merge-viewer}

Tampoc. El teu client de git ja ho fa millor del que nosaltres mai podríem. Nosaltres només ens assegurem que cada workstream tingui una branch neta llesta per a revisió. Estàs mantenint les teves PRs petites i evitant conflictes de merge, oi? ...Oi?

---

## Resolució de problemes {#troubleshooting}

#### "Tools not found" {#tools-not-found}

Dockyard detecta les eines des del teu shell de login. Si `claude`, `gh`, `git`, o `tmux` no apareixen:

- Assegura't que estan al PATH del teu shell
- Usuaris de Fish 4.0 i Nix: l'app gestiona aquests entorns, però si alguna cosa no va bé, comprova Settings > Environment

#### Les sessions de tmux no persisteixen {#tmux-sessions-not-persisting}

- Verifica que tmux està instal·lat i detectat (Settings > Environment)
- Dockyard utilitza el seu propi socket de tmux (`-L dockyard`), així que la teva configuració personal de tmux no interferirà

#### Port no detectat {#port-not-detected}

- Assegura't que el teu run script utilitza `$DY_PORT` (o que el port es detecta des de l'arbre de processos)
- El llançador `dy-run` embolcalla el run script, monitoritza els processos fills per trobar listeners TCP
- Comprova Settings > Advanced > Detailed logging per a sortida de depuració

#### Alguna altra cosa no funciona? {#something-else-broken}

- [Informa'ns d'un error](https://github.com/barnolacesc/dockyard/issues/new?template=bug_report.yml) — explica'ns què ha anat malament
- [Envia un fix prompt](https://github.com/barnolacesc/dockyard/issues/new?template=fix_prompt.yml) — escriu el prompt, deixarem que l'agent ho intenti
- [Alguna altra cosa](https://github.com/barnolacesc/dockyard/issues/new) — idees, preguntes, dubtes existencials
