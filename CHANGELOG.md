# Changelog

## [0.2.11](https://github.com/barnolacesc/dockyard/compare/v0.2.10...v0.2.11) (2027-01-02)


### Features

* **browser:** let agents open and reuse their workstream’s Agent Browser ([#362](https://github.com/barnolacesc/dockyard/issues/362)) ([9fda6c7](https://github.com/barnolacesc/dockyard/commit/9fda6c7ccbf556b4d8e46f89c4f28ce17a990968)), closes [#359](https://github.com/barnolacesc/dockyard/issues/359)
* **terminal:** open quiet alerts in the tab that sent them ([#360](https://github.com/barnolacesc/dockyard/issues/360)) ([2fc702d](https://github.com/barnolacesc/dockyard/commit/2fc702dbec958a96aabf1aec4eecc217635e533f))


### Bug Fixes

* **worktrees:** show prune progress and refresh confirmed Git results ([#363](https://github.com/barnolacesc/dockyard/issues/363)) ([e11efba](https://github.com/barnolacesc/dockyard/commit/e11efbad30c59fc65a79a9b7079b58909b828472))

## [0.2.10](https://github.com/barnolacesc/dockyard/compare/v0.2.9...v0.2.10) (2026-12-29)


### Features

* **project:** compare shared files across active workstreams ([#357](https://github.com/barnolacesc/dockyard/issues/357)) ([87f2792](https://github.com/barnolacesc/dockyard/commit/87f279290fe2dfdc56f5205a47dfa3b0309c265f))


### Bug Fixes

* **companion:** focus the drawer and quick prompts as they open on iPhone ([#354](https://github.com/barnolacesc/dockyard/issues/354)) ([b8d0ac5](https://github.com/barnolacesc/dockyard/commit/b8d0ac5b8d1ec72507397ccd695f7f6b8190a6b5))
* **terminal:** keep the active app focused and smooth floating terminal drags ([#331](https://github.com/barnolacesc/dockyard/issues/331)) ([a95c802](https://github.com/barnolacesc/dockyard/commit/a95c802f788f2d3dc62201337a30b7958b072b04)), closes [#330](https://github.com/barnolacesc/dockyard/issues/330)


### Performance

* **cli:** keep resource queries independent of inactive worktree status ([#356](https://github.com/barnolacesc/dockyard/issues/356)) ([1669e33](https://github.com/barnolacesc/dockyard/commit/1669e3373920d97a7a7de206787281fcd29a11c4))
* **cli:** profile resource queries and retained terminals in isolation ([#355](https://github.com/barnolacesc/dockyard/issues/355)) ([251a195](https://github.com/barnolacesc/dockyard/commit/251a19515325c0222f7be9c3de3929e7d4469f3d))

## [0.2.9](https://github.com/barnolacesc/dockyard/compare/v0.2.8...v0.2.9) (2026-12-29)


### Features

* **agents:** show each subagent’s latest activity on the Agent tab ([#319](https://github.com/barnolacesc/dockyard/issues/319)) ([ef3d8ed](https://github.com/barnolacesc/dockyard/commit/ef3d8ed4ad44c3c63601784d6f9f3fdd8d10399b))
* **attention:** add floating attention panel with native browser launch ([#308](https://github.com/barnolacesc/dockyard/issues/308)) ([393f99a](https://github.com/barnolacesc/dockyard/commit/393f99a6919eb9091924022c357cb795921d5d7a))
* **cli:** turn dy into a local agent coordination CLI ([#312](https://github.com/barnolacesc/dockyard/issues/312)) ([8ed9e3a](https://github.com/barnolacesc/dockyard/commit/8ed9e3af077f5771953c3f9a0f782323990e1c74))
* **companion:** add 6-digit pairing code alongside QR and token auth ([#300](https://github.com/barnolacesc/dockyard/issues/300)) ([8718f2d](https://github.com/barnolacesc/dockyard/commit/8718f2d02fcd2540aad96da4acabc1d90fe1db07))
* **companion:** deliver iPhone alerts and open the right workstream ([#310](https://github.com/barnolacesc/dockyard/issues/310)) ([fb36919](https://github.com/barnolacesc/dockyard/commit/fb36919a6ac13c4f81ab1e55800706a0587bded3))
* **companion:** hand off browser control with explicit Mac approval ([#323](https://github.com/barnolacesc/dockyard/issues/323)) ([a414189](https://github.com/barnolacesc/dockyard/commit/a4141895b9ac8568cd85c2887c1688ea5a99dd98))
* **companion:** open the terminal first and choose a workstream model ([#311](https://github.com/barnolacesc/dockyard/issues/311)) ([dcbf306](https://github.com/barnolacesc/dockyard/commit/dcbf30673ddd83e376b791fdb73d0d2542ccbe8f))
* **companion:** restore the active task and limit push alerts to actionable work ([#320](https://github.com/barnolacesc/dockyard/issues/320)) ([d39bb09](https://github.com/barnolacesc/dockyard/commit/d39bb09e0f85498869cf0b83325c974e460270ac))
* **companion:** show bounded previews of the workstream’s Agent Browser ([#322](https://github.com/barnolacesc/dockyard/issues/322)) ([c0228ac](https://github.com/barnolacesc/dockyard/commit/c0228ac98171b7662e64311c6d991f5351ae456a))
* **settings:** show macOS permissions and support stable local signing ([#313](https://github.com/barnolacesc/dockyard/issues/313)) ([a3b13b6](https://github.com/barnolacesc/dockyard/commit/a3b13b66684fdc3d151ee696288d9f54f81747a3))
* **sidebar:** show open workspace tabs under workstreams ([#306](https://github.com/barnolacesc/dockyard/issues/306)) ([ed035e5](https://github.com/barnolacesc/dockyard/commit/ed035e59e4f8318ff0890ada5011fab6c99d10ed))
* **sidebar:** show project terminals and their active coding agents ([#314](https://github.com/barnolacesc/dockyard/issues/314)) ([e8cfd78](https://github.com/barnolacesc/dockyard/commit/e8cfd78d9fc85374d16516a1968e49dff6cba7ce))
* **sidebar:** show the selected provider in the usage meter ([#303](https://github.com/barnolacesc/dockyard/issues/303)) ([111b6fe](https://github.com/barnolacesc/dockyard/commit/111b6fe657bb8613a0b8083cd346081b65495515))
* **sidebar:** start with projects and give workstream titles more room ([#302](https://github.com/barnolacesc/dockyard/issues/302)) ([0a295a0](https://github.com/barnolacesc/dockyard/commit/0a295a0c4248b6f40d87a77defe59d4f3b4f734c))
* **updates:** reconnect running Coding Agents after Dockyard restarts ([#316](https://github.com/barnolacesc/dockyard/issues/316)) ([5869a67](https://github.com/barnolacesc/dockyard/commit/5869a670cd7d35fc7cce56874fe8a1b8196565db))


### Bug Fixes

* **agents:** create private state directories before publishing snapshots ([#327](https://github.com/barnolacesc/dockyard/issues/327)) ([4a95364](https://github.com/barnolacesc/dockyard/commit/4a95364e3d455842343860ef3f1bd79a00b98a41))
* **agents:** serialize subagent activity and stop hooks ([#329](https://github.com/barnolacesc/dockyard/issues/329)) ([f99beb3](https://github.com/barnolacesc/dockyard/commit/f99beb39cf21703287e645e47e8306657e8cbdb9))
* **cli:** keep tmux sessions visible in non-UTF-8 locales ([#315](https://github.com/barnolacesc/dockyard/issues/315)) ([a0e8121](https://github.com/barnolacesc/dockyard/commit/a0e8121103c47b2162222186f1a0816820541946))
* **companion:** group mobile section counts and project names with their headings ([f648ed5](https://github.com/barnolacesc/dockyard/commit/f648ed5b26110784d6d246b086a04cede380f463))
* **companion:** improve mobile navigation, pairing help and offline recovery ([#321](https://github.com/barnolacesc/dockyard/issues/321)) ([86a063e](https://github.com/barnolacesc/dockyard/commit/86a063e6ae6bdbf49fec8c5c0807df09ab22a2d2))
* **companion:** keep the approval port and code visible on narrow windows ([#325](https://github.com/barnolacesc/dockyard/issues/325)) ([2921ebb](https://github.com/barnolacesc/dockyard/commit/2921ebb17db98cc69fd030279529af13cbb30b2d))
* **companion:** make mobile headings accessible and register routes before reconnects ([#324](https://github.com/barnolacesc/dockyard/issues/324)) ([bada1dd](https://github.com/barnolacesc/dockyard/commit/bada1dd0d2817546d2e82c90ead7e7d2832b48dc))
* **companion:** optimize iPhone layout, terminal controls, and Catalan localization ([#307](https://github.com/barnolacesc/dockyard/issues/307)) ([37e91a6](https://github.com/barnolacesc/dockyard/commit/37e91a6bf5af2736fdb790ac4199406b18ec5ecd))
* **companion:** refresh cached assets and verify localized accessible headings ([219ea09](https://github.com/barnolacesc/dockyard/commit/219ea09d585df53cf966afa26aaba0d5b88550ba))
* **companion:** register all routes before accepting connections ([1165262](https://github.com/barnolacesc/dockyard/commit/11652625bd1dd717f6e96bf2e562e07508242b7a))
* **terminal:** keep floating and project shells running across restarts ([#317](https://github.com/barnolacesc/dockyard/issues/317)) ([8f1fcf2](https://github.com/barnolacesc/dockyard/commit/8f1fcf2525aa3ff24055653c4a31273163a781bf))
* **terminal:** prevent use-after-free in ghostty surface close callback ([#309](https://github.com/barnolacesc/dockyard/issues/309)) ([2c28448](https://github.com/barnolacesc/dockyard/commit/2c28448603678d1b919b7ba920c91a0494b4053a))
* **terminal:** restore tmux scrollback and isolate agy --resume sessions ([#301](https://github.com/barnolacesc/dockyard/issues/301)) ([6aab7df](https://github.com/barnolacesc/dockyard/commit/6aab7dfd227be53acf0c2e74531babc45862ec8c))
* **updates:** separate background installs from restart in compact notices ([#318](https://github.com/barnolacesc/dockyard/issues/318)) ([81b4df8](https://github.com/barnolacesc/dockyard/commit/81b4df840921b18863ef198888139de29bc391d4))
* **whats-new:** show the sidebar changes in 0.2.9 ([#305](https://github.com/barnolacesc/dockyard/issues/305)) ([95d2f9e](https://github.com/barnolacesc/dockyard/commit/95d2f9ed0e0f0186a349bae808bffa5666ce1205))


### Miscellaneous

* **companion:** verify accessible headings against corrected route registration ([ac012c8](https://github.com/barnolacesc/dockyard/commit/ac012c8b753d928e2689258a1cc72dc6ba6fb534))


### Documentation

* **website:** point Dockyard downloads to the latest GitHub release ([#328](https://github.com/barnolacesc/dockyard/issues/328)) ([762d8b7](https://github.com/barnolacesc/dockyard/commit/762d8b749bcc0c849230681a22b50e0fa7030921))

## [0.2.8](https://github.com/barnolacesc/dockyard/compare/v0.2.7...v0.2.8) (2026-12-13)


### Features

* add Pi coding agent harness support ([#275](https://github.com/barnolacesc/dockyard/issues/275)) ([ffed2bf](https://github.com/barnolacesc/dockyard/commit/ffed2bf16870586f45023bd7bb9b0497f9760805))
* **agent:** auto-trust worktrees in Antigravity CLI settings ([#279](https://github.com/barnolacesc/dockyard/issues/279)) ([1b4a7dd](https://github.com/barnolacesc/dockyard/commit/1b4a7dde47783140576ea55039a5e59beab63c18))
* **browser:** add mobile view toggle with device emulation ([#268](https://github.com/barnolacesc/dockyard/issues/268)) ([20761ad](https://github.com/barnolacesc/dockyard/commit/20761ad97de8a459dc9c0ce48857ee6cf2337976))
* **companion:** add mobile companion PWA with image upload, workstream drawer, and docs ([#284](https://github.com/barnolacesc/dockyard/issues/284)) ([88a3414](https://github.com/barnolacesc/dockyard/commit/88a3414ef4d526409880dcbbbec7a1ac87d31d0f))
* **companion:** add mobile PWA companion server and pairing UI ([#280](https://github.com/barnolacesc/dockyard/issues/280)) ([eb59888](https://github.com/barnolacesc/dockyard/commit/eb59888fafc6334d618335226ba2dfb2d8baf0a1))
* **companion:** add workstream creation modal and launch default agent on mobile ([#285](https://github.com/barnolacesc/dockyard/issues/285)) ([548536e](https://github.com/barnolacesc/dockyard/commit/548536ef5aa1713753baad055ab8186d1102dcf3))
* **companion:** custom base URL, token persistence, and responsive mobile layout ([#286](https://github.com/barnolacesc/dockyard/issues/286)) ([d92faef](https://github.com/barnolacesc/dockyard/commit/d92faef619b9b8b09492c6380460d85dec85d321))
* **companion:** display model quota remaining percentages in header ([#287](https://github.com/barnolacesc/dockyard/issues/287)) ([e2faee7](https://github.com/barnolacesc/dockyard/commit/e2faee729f333561c607f982773864d98c1f5b3b))
* **companion:** task-first inbox, reliable mobile reply loop, and activity timeline ([#297](https://github.com/barnolacesc/dockyard/issues/297)) ([3d5c0d9](https://github.com/barnolacesc/dockyard/commit/3d5c0d9ed2b445168c2954feb362cba4634ef17b))
* **notifications:** reliable desktop alerts, mobile quick prompts, and iOS Web Push ([#299](https://github.com/barnolacesc/dockyard/issues/299)) ([dfd09fe](https://github.com/barnolacesc/dockyard/commit/dfd09fec8bf4e9c53dcca2fcfb9add19616ae4c4))
* **settings:** add search filter to settings pane ([#276](https://github.com/barnolacesc/dockyard/issues/276)) ([4045d76](https://github.com/barnolacesc/dockyard/commit/4045d765acfc442ea1057c50c731da63214ae285)), closes [#274](https://github.com/barnolacesc/dockyard/issues/274)
* show LLM provider icon on workstream tab and sidebar ([#269](https://github.com/barnolacesc/dockyard/issues/269)) ([9038207](https://github.com/barnolacesc/dockyard/commit/903820763f1dc0e1d0106fb8aead98a452b30b32))
* **terminal:** add resizable native floating panel with multi-tab support ([#263](https://github.com/barnolacesc/dockyard/issues/263)) ([256b1d5](https://github.com/barnolacesc/dockyard/commit/256b1d5cbd211c7f425e62aab134b9307a85ce54))
* **terminal:** improve floating terminal window and draggable launcher bubble ([#270](https://github.com/barnolacesc/dockyard/issues/270)) ([f196cb3](https://github.com/barnolacesc/dockyard/commit/f196cb379daeeac18897d393604288f90da78d48))
* **updater:** add configurable release channel for updates ([#267](https://github.com/barnolacesc/dockyard/issues/267)) ([84fc485](https://github.com/barnolacesc/dockyard/commit/84fc48520a8a411850a47949754da17cefa0efda))
* **views:** display model provider icon in project overview, info header, and attention views ([#271](https://github.com/barnolacesc/dockyard/issues/271)) ([23c3483](https://github.com/barnolacesc/dockyard/commit/23c3483c905146ef60b62b0a27dc4a54567078d9))
* **website:** add screenshot showcase with modal lightbox and feature tours ([#277](https://github.com/barnolacesc/dockyard/issues/277)) ([d6c3a5a](https://github.com/barnolacesc/dockyard/commit/d6c3a5aa9d20d781dde52e61acef01a3043a698b))
* **website:** align showcase screenshots with local environment and side-by-side workflow ([#281](https://github.com/barnolacesc/dockyard/issues/281)) ([45a20d1](https://github.com/barnolacesc/dockyard/commit/45a20d179f8f363909798d825e8af9b4bfd0708d))
* **website:** refresh site and prepare container deployment ([#273](https://github.com/barnolacesc/dockyard/issues/273)) ([180ff75](https://github.com/barnolacesc/dockyard/commit/180ff75f482e3ee5eac7dd343a08b131bda20805))


### Bug Fixes

* **agent:** isolate codex sessions and preserve associations on generic startup failures ([#266](https://github.com/barnolacesc/dockyard/issues/266)) ([f3095c2](https://github.com/barnolacesc/dockyard/commit/f3095c2bf5aa2883bc38cefe358ac68e89c7cc04))
* **agent:** recover AGY status after missed start events ([#265](https://github.com/barnolacesc/dockyard/issues/265)) ([b7fcfe0](https://github.com/barnolacesc/dockyard/commit/b7fcfe0ba5e73fb22a2ff2d02e791a2c2b066aa7))
* **terminal:** ensure floating global terminal panel remains in foreground on deactivation ([#272](https://github.com/barnolacesc/dockyard/issues/272)) ([4c0124f](https://github.com/barnolacesc/dockyard/commit/4c0124f903ce58089df9f8c0c5bde39560da2879))
* **terminal:** inject surfaceCache environment into FloatingTerminalPanel ([#260](https://github.com/barnolacesc/dockyard/issues/260)) ([495f16c](https://github.com/barnolacesc/dockyard/commit/495f16c533130b53d3e6be7a5fce0d64278f4ed9))
* **terminal:** wrap editor command in login shell to inherit PATH ([#278](https://github.com/barnolacesc/dockyard/issues/278)) ([720c01d](https://github.com/barnolacesc/dockyard/commit/720c01ddaa2af1118a5e513818a88aa9fc4ff214))


### Performance

* **terminal:** make global terminal window movement 120fps smooth and responsive ([#262](https://github.com/barnolacesc/dockyard/issues/262)) ([35057fe](https://github.com/barnolacesc/dockyard/commit/35057fef0aa1943bf0a639a964f1b0953bbc946c))

## [0.2.7](https://github.com/barnolacesc/dockyard/compare/v0.2.6...v0.2.7) (2026-10-04)


### Features

* add icons and emojis for projects ([#255](https://github.com/barnolacesc/dockyard/issues/255)) ([3db01db](https://github.com/barnolacesc/dockyard/commit/3db01dbbbe1ad9c691d6bb64a853d71f688f9ce6))
* add persistent floating Global Terminal ([#259](https://github.com/barnolacesc/dockyard/issues/259)) ([9d63ddd](https://github.com/barnolacesc/dockyard/commit/9d63ddd376593e77ad03d99408a00e102f9c343e))
* **agent:** autofill issue contents when starting issue workstream ([#256](https://github.com/barnolacesc/dockyard/issues/256)) ([ce10e59](https://github.com/barnolacesc/dockyard/commit/ce10e59ebdfbfb5137c1b4e760842237a30aa116))
* **browser:** add agent-controlled Terminal Browser ([#254](https://github.com/barnolacesc/dockyard/issues/254)) ([4885906](https://github.com/barnolacesc/dockyard/commit/4885906c373cf0f930720b2548c04ef69945f18b))
* **sidebar:** auto-load scrollable GitHub issues and copy prompt on creation ([#249](https://github.com/barnolacesc/dockyard/issues/249)) ([d4ff128](https://github.com/barnolacesc/dockyard/commit/d4ff128d35fd70f05377917ba392a77273e46c8b))
* **ui:** improve workstream status lifecycle and active action tracking ([#258](https://github.com/barnolacesc/dockyard/issues/258)) ([7d1a3cf](https://github.com/barnolacesc/dockyard/commit/7d1a3cf967a577f502dca06dcf0a36f6961a5681))
* **ui:** refine workstream lifecycle states and fix warning pill contrast ([#251](https://github.com/barnolacesc/dockyard/issues/251)) ([840d582](https://github.com/barnolacesc/dockyard/commit/840d582cfadf576ff7bda137ee0c06f37163b390))


### Bug Fixes

* **agent:** scope agy session continuation to workspaces with existing conversations ([#252](https://github.com/barnolacesc/dockyard/issues/252)) ([801bd70](https://github.com/barnolacesc/dockyard/commit/801bd70ca337b5c5b68f126a7a855c2c2a7a33d3))

## [0.2.6](https://github.com/barnolacesc/dockyard/compare/v0.2.5...v0.2.6) (2026-09-21)


### Features

* add actionable agent attention notifications ([#213](https://github.com/barnolacesc/dockyard/issues/213)) ([91eec20](https://github.com/barnolacesc/dockyard/commit/91eec203d1118da30c9c86e1169a0e4ff24dee32))
* add Antigravity CLI (agy) support replacing legacy Gemini CLI ([#236](https://github.com/barnolacesc/dockyard/issues/236)) ([62c8b3d](https://github.com/barnolacesc/dockyard/commit/62c8b3dd1be8c8cd57f34429a24db0a725b348b1))
* add caffeinate mode ([#226](https://github.com/barnolacesc/dockyard/issues/226)) ([078c5da](https://github.com/barnolacesc/dockyard/commit/078c5dac52e6b905616886d423ab32df986edee2))
* add project root terminal ([#210](https://github.com/barnolacesc/dockyard/issues/210)) ([d12c7a5](https://github.com/barnolacesc/dockyard/commit/d12c7a5c8701c9cae7dc652ff9fd0c81a86bdf1f))
* **agent:** add Antigravity CLI (agy) lifecycle hooks and permission bypass ([#240](https://github.com/barnolacesc/dockyard/issues/240)) ([87fe408](https://github.com/barnolacesc/dockyard/commit/87fe408395c51d759a5e9e194be022945acb7b9a))
* **agent:** show active subagents in sidebar and workspace tab bar ([#247](https://github.com/barnolacesc/dockyard/issues/247)) ([6a9a9e8](https://github.com/barnolacesc/dockyard/commit/6a9a9e857a2da13dd372a43c59bfc7c93bea93f5))
* **attention:** add Dockyard work overview ([#221](https://github.com/barnolacesc/dockyard/issues/221)) ([36b9173](https://github.com/barnolacesc/dockyard/commit/36b917393f1504f5b5dade1688088cdd8c23514e))
* **browser:** persistent session and configurable link opening ([#244](https://github.com/barnolacesc/dockyard/issues/244)) ([830933b](https://github.com/barnolacesc/dockyard/commit/830933bccb6434782e26de79fc182d48d0256511))
* **caffeinate:** add sidebar toggle to cycle sleep modes ([#246](https://github.com/barnolacesc/dockyard/issues/246)) ([92ece1f](https://github.com/barnolacesc/dockyard/commit/92ece1f417d21b322bfc84d6eaab4790f0c0ecf4))
* configure workstreams from GitHub issues ([#220](https://github.com/barnolacesc/dockyard/issues/220)) ([8933bf2](https://github.com/barnolacesc/dockyard/commit/8933bf2a9ef7a237f7b73d0b7b0a4fc93323e1a6))
* **info:** improve worktree management and uncommitted changes handling ([#239](https://github.com/barnolacesc/dockyard/issues/239)) ([10c859e](https://github.com/barnolacesc/dockyard/commit/10c859e1da55fd2c53e6e9e6d5e0d71494da7ef0))
* **project:** add overview and terminal tabs with script configuration ([#238](https://github.com/barnolacesc/dockyard/issues/238)) ([263285e](https://github.com/barnolacesc/dockyard/commit/263285ea6c27fc7773a2546e6a267f0c57af8c11))
* rename Codex and OpenCode workstreams ([#217](https://github.com/barnolacesc/dockyard/issues/217)) ([9d27d0d](https://github.com/barnolacesc/dockyard/commit/9d27d0d6a22a94c92aeadced4ec192c419e942d3))
* show pull request CI checks ([#219](https://github.com/barnolacesc/dockyard/issues/219)) ([adf0196](https://github.com/barnolacesc/dockyard/commit/adf01960c5cb2728e5fe85aeed9192ec698dfe42))
* **sidebar:** report all PR statuses, merge conflicts, and CodeRabbit reviews ([#245](https://github.com/barnolacesc/dockyard/issues/245)) ([39fc5cc](https://github.com/barnolacesc/dockyard/commit/39fc5ccc2593d44150dae75de5ff287a294da200))
* **workspace:** collapse run script console and redesign workstream info layout ([#243](https://github.com/barnolacesc/dockyard/issues/243)) ([6e16046](https://github.com/barnolacesc/dockyard/commit/6e1604654ebf7b002e5a0499ebdf3034ce263ca6))
* **workspace:** redesign top bar with lifecycle pill and ai reviewer action ([#242](https://github.com/barnolacesc/dockyard/issues/242)) ([0d21219](https://github.com/barnolacesc/dockyard/commit/0d21219d7ddd25487cac7ae92c7efb79e7e7f8d5))
* **workstream:** toggle dangerous permissions in creation sheet ([#241](https://github.com/barnolacesc/dockyard/issues/241)) ([88e9883](https://github.com/barnolacesc/dockyard/commit/88e9883ba78a178f62e12b4b8214438c09f4d062))


### Bug Fixes

* **agent:** bound state cache reads ([#224](https://github.com/barnolacesc/dockyard/issues/224)) ([9a8d5c1](https://github.com/barnolacesc/dockyard/commit/9a8d5c151b8e9234750053b6abb3cfc4750e1b72))
* **attention:** show only current workspaces ([#216](https://github.com/barnolacesc/dockyard/issues/216)) ([6865dcc](https://github.com/barnolacesc/dockyard/commit/6865dcc9541c2d0440d1c729fb696092c7d589ff))
* **git:** bound repository exclude reads ([#234](https://github.com/barnolacesc/dockyard/issues/234)) ([67c5e05](https://github.com/barnolacesc/dockyard/commit/67c5e059802fc37b7b770614310057c56f634d7f))
* rename task tabs and branches separately ([#222](https://github.com/barnolacesc/dockyard/issues/222)) ([aef9b35](https://github.com/barnolacesc/dockyard/commit/aef9b350dce00b38f19cdc8ef268e07e899febb0))
* **settings:** bound CLI validation reads ([#232](https://github.com/barnolacesc/dockyard/issues/232)) ([69f2b88](https://github.com/barnolacesc/dockyard/commit/69f2b882a56fc8893e7d0a8e15e18e8b78b6e3bb))
* **setup:** bound output delivery backlog ([#230](https://github.com/barnolacesc/dockyard/issues/230)) ([2241ad3](https://github.com/barnolacesc/dockyard/commit/2241ad3feaf5be4fc11a0dd52ccb27bfa0403f69))
* **updater:** complete background source updates ([#227](https://github.com/barnolacesc/dockyard/issues/227)) ([e7c236c](https://github.com/barnolacesc/dockyard/commit/e7c236cf66e3d7d11d4985397715ce2b144098c8))
* **updater:** run source updates without terminal windows ([#215](https://github.com/barnolacesc/dockyard/issues/215)) ([34ecd1e](https://github.com/barnolacesc/dockyard/commit/34ecd1e0efb3eedb025bec1f02aa40bcffc79e6a))


### Refactoring

* **editor:** remove Monaco editor and use terminal editor for Cmd+O ([#237](https://github.com/barnolacesc/dockyard/issues/237)) ([9dc2d31](https://github.com/barnolacesc/dockyard/commit/9dc2d3105c8b2798419bed093a3b82ec25428a78))
* **localization:** support English and Catalan only ([#218](https://github.com/barnolacesc/dockyard/issues/218)) ([8bd5f85](https://github.com/barnolacesc/dockyard/commit/8bd5f85b2b072ae79bd92214ed893e98bca746c3))
* **sidebar:** remove recent workstreams section ([#248](https://github.com/barnolacesc/dockyard/issues/248)) ([fad6746](https://github.com/barnolacesc/dockyard/commit/fad6746cc836dced2ff5a99664ad87c0b27ea539))


### Documentation

* **roadmap:** reconcile post-weekend product priorities ([#235](https://github.com/barnolacesc/dockyard/issues/235)) ([3d45ea4](https://github.com/barnolacesc/dockyard/commit/3d45ea47badeada5b72c4dc79757489300870efb))
* specify agent attention notifications ([#211](https://github.com/barnolacesc/dockyard/issues/211)) ([60f0e2e](https://github.com/barnolacesc/dockyard/commit/60f0e2eee5c3db31769651cf352a576cd507368e))

## [0.2.5](https://github.com/barnolacesc/dockyard/compare/v0.2.4...v0.2.5) (2026-09-11)


### Features

* integrate remaining workstream and persistence changes ([#209](https://github.com/barnolacesc/dockyard/issues/209)) ([305323b](https://github.com/barnolacesc/dockyard/commit/305323b4ce8e110d08e570af7805a12d11b080c8))


### Bug Fixes

* **cache:** bound legacy migration enumeration ([#199](https://github.com/barnolacesc/dockyard/issues/199)) ([5450320](https://github.com/barnolacesc/dockyard/commit/54503203d9098a7231c08266f532350713954b48))
* **dev:** launch current debug build ([763e906](https://github.com/barnolacesc/dockyard/commit/763e90605df79acd609a171a2b0ff4de99b4a8b4))
* **persistence:** bound project snapshot decoding ([#201](https://github.com/barnolacesc/dockyard/issues/201)) ([9215bf5](https://github.com/barnolacesc/dockyard/commit/9215bf5a6e764ca608fa7c16e75baf379dc77e58))
* **terminal:** support macOS dictation ([af3fef5](https://github.com/barnolacesc/dockyard/commit/af3fef5c1faac6e46b9ba60fb4abe93db97ba1b3))
* **terminal:** support macOS dictation ([e24314c](https://github.com/barnolacesc/dockyard/commit/e24314c941112fb5348983b6fe7df98105414722))
* **workspace:** make blocking notices passive ([#208](https://github.com/barnolacesc/dockyard/issues/208)) ([9edbb7f](https://github.com/barnolacesc/dockyard/commit/9edbb7fc5d1cfd227813f73d35cd8064283c1ed6))

## [0.2.4](https://github.com/barnolacesc/dockyard/compare/v0.2.3...v0.2.4) (2026-09-08)


### Features

* **sidebar:** add persistent project colors ([bbd4a54](https://github.com/barnolacesc/dockyard/commit/bbd4a5430df7785cb0c8cb1e4959eabbc46a5562))
* **sidebar:** add persistent project colors ([35e78f6](https://github.com/barnolacesc/dockyard/commit/35e78f69d0c7623a0dbefd7c8324324e0df7d740))


### Bug Fixes

* **updater:** detect stale running builds ([f2a5a00](https://github.com/barnolacesc/dockyard/commit/f2a5a0074f8d2aa2570e29c5669a4669f7e2cb7c))
* **updater:** detect stale running builds ([cdcc6ae](https://github.com/barnolacesc/dockyard/commit/cdcc6aea4ecb9b89ec85e061bb1f9f645fa9958b))

## [0.2.3](https://github.com/barnolacesc/dockyard/compare/v0.2.2...v0.2.3) (2026-09-08)


### Features

* **ui:** add agent attention workspace ([dfb1ef0](https://github.com/barnolacesc/dockyard/commit/dfb1ef0c716ad045cf4e515ceaf041ba3065a24a))
* **ui:** add agent attention workspace ([bc3f0cd](https://github.com/barnolacesc/dockyard/commit/bc3f0cdae0368180af39928ee2f6531caec6c4d3))


### Bug Fixes

* **ui:** tighten sidebar row spacing ([8691129](https://github.com/barnolacesc/dockyard/commit/869112909da629f1291b68b4c3afac82af716896))
* **ui:** tighten sidebar row spacing ([ccec6d7](https://github.com/barnolacesc/dockyard/commit/ccec6d7fdc75d8532efc796122095dc5c39843c0))

## [0.2.2](https://github.com/barnolacesc/dockyard/compare/v0.2.1...v0.2.2) (2026-09-08)


### Features

* add getting-started tour flow content ([982523b](https://github.com/barnolacesc/dockyard/commit/982523bc8112c2548a78cc2466d8bee3da3724a5))
* add interactive getting-started tour and what's new panel ([c300666](https://github.com/barnolacesc/dockyard/commit/c300666af4bf20edc4bb1b34ce9b34924cb30462))
* add tour data model and anchor plumbing ([6fbfe8d](https://github.com/barnolacesc/dockyard/commit/6fbfe8d2acabd3e336cafd8193ef6272524e716b))
* add tour entry points in Help menu and onboarding ([52f3619](https://github.com/barnolacesc/dockyard/commit/52f36198109bc73d74379d78b30d049d839be106))
* add tour overlay, anchors, and run/config event posts ([daff1b8](https://github.com/barnolacesc/dockyard/commit/daff1b84d0335fe71e2c16d241fa7bc8edf7c917))
* add TourController with notification-driven advancement ([22b405e](https://github.com/barnolacesc/dockyard/commit/22b405e8af44e39b4187e97b843395bec94d6468))
* add what's new gate, models, and catalog ([bad3ba9](https://github.com/barnolacesc/dockyard/commit/bad3ba96eaead1ada0c1f413cbc47eb9abf38cba))
* add what's new panel with per-version gate ([2ec9119](https://github.com/barnolacesc/dockyard/commit/2ec9119ec8dd45bbc48fde5d5fdd0ab03bc17a8f))
* **agent:** aggregate Claude subagent status ([cd99804](https://github.com/barnolacesc/dockyard/commit/cd99804ecaa0805f6bccfdb64ff21c7c8020deed))
* **agent:** define capability contract ([136ebe1](https://github.com/barnolacesc/dockyard/commit/136ebe128b94c6910379bd1008ac6adef5b1c43a))
* **agent:** define capability contract ([cb35e3d](https://github.com/barnolacesc/dockyard/commit/cb35e3d521d539eb3f43db6615268a8a6b4a2bce))
* **github:** add issue task preview model ([56a5e63](https://github.com/barnolacesc/dockyard/commit/56a5e63fa5db0aef5726778ccf13dc13b89c03a4))
* name agent sessions after the task branch ([840b9b4](https://github.com/barnolacesc/dockyard/commit/840b9b42e3da19d7aa535eecdae114c4d8a4bd41))
* name Claude Code agent sessions after the task branch ([7e72699](https://github.com/barnolacesc/dockyard/commit/7e72699bbc7551f1956b27009b121647ae50e551))
* show Claude in Chrome activity ([aabce5f](https://github.com/barnolacesc/dockyard/commit/aabce5f62ea4db204d1d02be4b3054b4a805ffe9))
* show Claude in Chrome activity ([bf0d04f](https://github.com/barnolacesc/dockyard/commit/bf0d04fa1f7ba7f3a433cfa3b89152db4d27fff4))
* **tour:** add passive power features showcase ([6bcc263](https://github.com/barnolacesc/dockyard/commit/6bcc2637580298642491cd58294151472b009b45))
* **tour:** add workspace tabs showcase ([35f280c](https://github.com/barnolacesc/dockyard/commit/35f280c4d20167f8605ce0379c266e062aaab78a))
* triage worktree list, delete branches on prune, fix stale overview ([6a8c87c](https://github.com/barnolacesc/dockyard/commit/6a8c87c3a41b8b6d5c502d9495db1225d3b4fd2b))
* **worktrees:** classify merged pull requests ([644d5da](https://github.com/barnolacesc/dockyard/commit/644d5da7367abacc2491ef47798518b2a10621d9))
* **worktrees:** classify merged pull requests ([bd5f8e5](https://github.com/barnolacesc/dockyard/commit/bd5f8e59f43224ead0961b0cd119c1e86e7f442c))


### Bug Fixes

* **actions:** bound PR mutation output ([d3595ef](https://github.com/barnolacesc/dockyard/commit/d3595ef215dc95c6e4b51a62dccf408d45e1930b))
* **actions:** bound push output ([af15566](https://github.com/barnolacesc/dockyard/commit/af1556673719e7f64e84fce91a2eb1e0cca7168d))
* **actions:** terminate cancelled PR mutations ([6753ae2](https://github.com/barnolacesc/dockyard/commit/6753ae25ddd36a1eba53abebcfa04c667a573eab))
* **actions:** terminate cancelled PR mutations ([8d87ab8](https://github.com/barnolacesc/dockyard/commit/8d87ab86bd9ea0dc07360206d9838731e75b2370))
* **browser:** bound state cache reads ([bfbfc9c](https://github.com/barnolacesc/dockyard/commit/bfbfc9ca28c21dfeaba48e2e83d372b8f75b4121))
* **browser:** bound state cache reads ([390f19b](https://github.com/barnolacesc/dockyard/commit/390f19b9412886c26393bef2cb1eee5f79eecb0e))
* **browser:** secure browser-state cache files ([440279c](https://github.com/barnolacesc/dockyard/commit/440279cf87bad71cd5396c2a5a896503f139a2bd))
* **config:** bound script configuration reads ([ed53f28](https://github.com/barnolacesc/dockyard/commit/ed53f28a2a2879ab1329d595c6f869d64b6cb9e2))
* **docs:** bound workstream preview reads ([459568d](https://github.com/barnolacesc/dockyard/commit/459568df3c297333b48aac18d2a53dabee49c7fb))
* **docs:** contain standard document reads ([d66ecb7](https://github.com/barnolacesc/dockyard/commit/d66ecb7ad3af685720356ef395cd56f825cd00b0))
* don't let untracked files block self-update rebase ([ecabe78](https://github.com/barnolacesc/dockyard/commit/ecabe78ee1ed8360fa7aec0ac53b5ad5b525daec))
* **editor:** bound Monaco resource responses ([bc89e4e](https://github.com/barnolacesc/dockyard/commit/bc89e4e989b488252cedb0723afb75c39b621529))
* **editor:** bound source-file reads ([37f5e0a](https://github.com/barnolacesc/dockyard/commit/37f5e0ac4944667969ba4e1cab1c09d382a6b92d))
* **editor:** contain close-tab saves ([ed95589](https://github.com/barnolacesc/dockyard/commit/ed955896ee1074ba10e1e4274308ad440ee9b779))
* **editor:** contain close-tab saves ([eef5f89](https://github.com/barnolacesc/dockyard/commit/eef5f898ac1084453608f32b2e1d7afd424a44a4))
* **editor:** contain Monaco resource paths ([05e3700](https://github.com/barnolacesc/dockyard/commit/05e37005c4f430ab2ed8b8a6f6649fbec8281824))
* **editor:** contain workspace file access ([8588a40](https://github.com/barnolacesc/dockyard/commit/8588a404efd62acf6add4dac27c74d6d9a7a2fe9))
* **environment:** bound description metadata reads ([e9bf004](https://github.com/barnolacesc/dockyard/commit/e9bf004524f57ad83761157e4a4783e079b8210f))
* **environment:** contain automatic activation paths ([7c78ec2](https://github.com/barnolacesc/dockyard/commit/7c78ec27a29b1b7668d2d16c00bb45c2e2a1cfa2))
* **environment:** contain automatic activation paths ([c3bb23a](https://github.com/barnolacesc/dockyard/commit/c3bb23aa85691d33e1c726fbd88fc9aa6f1da574))
* force worktree removal in prune to handle populated submodules ([0dbcd7e](https://github.com/barnolacesc/dockyard/commit/0dbcd7e5a3d49fa15dcaba6ee4ef96183c5e29ee))
* **github:** bound read-only metadata probes ([96e331e](https://github.com/barnolacesc/dockyard/commit/96e331e484a7ce21f08e03ffe812e691b39da771))
* **github:** preserve Unicode issue text ([6561d28](https://github.com/barnolacesc/dockyard/commit/6561d2887ec5acb83b898610926451a20d014550))
* **git:** preserve dirty default checkout ([fce9d0f](https://github.com/barnolacesc/dockyard/commit/fce9d0f61ee8b673ea1f09f27cb82e7d0245b5fb))
* **git:** preserve dirty default checkout ([de12c16](https://github.com/barnolacesc/dockyard/commit/de12c168a33df5d5e4e28d6b20f581099a08d8b4))
* **logging:** bound unified-log polling snapshots ([78fd3f3](https://github.com/barnolacesc/dockyard/commit/78fd3f37e63b3cfdb65bc1720f2a61150bb5e715))
* **logging:** cap detailed launch log growth ([f8848ce](https://github.com/barnolacesc/dockyard/commit/f8848cea46f494c69dc51a5accd38eb4bf1bbb5a))
* **logging:** secure detailed launch logs ([8b31afc](https://github.com/barnolacesc/dockyard/commit/8b31afc19b0012f57df5d695be33d092298b3352))
* **opencode:** account for debug tmux session name ([ac3e684](https://github.com/barnolacesc/dockyard/commit/ac3e684acbcc340ac7932d78b741c0d387eb3688))
* **opencode:** define supported agent capabilities ([9ec32a3](https://github.com/barnolacesc/dockyard/commit/9ec32a3fa986e849cb50d9b8659db0d40dcdf1df))
* **opencode:** define supported agent capabilities ([6532089](https://github.com/barnolacesc/dockyard/commit/6532089230fe852a03f8005010201b890d513d8e))
* **paths:** respect home directory boundary ([d386331](https://github.com/barnolacesc/dockyard/commit/d3863310954a0d58007e78a8f2a5f17a8270cc49))
* **persistence:** enforce private state directories ([05e2a67](https://github.com/barnolacesc/dockyard/commit/05e2a679e045e19fd4f99c5734b5777edfdff801))
* **persistence:** isolate malformed project records ([fe3a7df](https://github.com/barnolacesc/dockyard/commit/fe3a7dfb23af02d71789ea62ba6fa3243c8d234e))
* **persistence:** isolate malformed project records ([51db415](https://github.com/barnolacesc/dockyard/commit/51db41588730f27142672e8c114719b8e68669b3))
* **persistence:** isolate malformed tab snapshots ([12af455](https://github.com/barnolacesc/dockyard/commit/12af45583ed9608ff42a0588850a99c05bee21a4))
* **persistence:** preserve cache migration destinations ([92ffc91](https://github.com/barnolacesc/dockyard/commit/92ffc913a22753ee1be933621096e9d1bc25eef2))
* **persistence:** preserve cache migration destinations ([1d0d9ef](https://github.com/barnolacesc/dockyard/commit/1d0d9efeee22f0b50da75a356c8bdd4b52dcb8a8))
* **persistence:** preserve valid setup completion state ([b34d5cd](https://github.com/barnolacesc/dockyard/commit/b34d5cd73746f6e1da86b62b849f614b01721c76))
* **persistence:** protect watcher state directories ([6b07927](https://github.com/barnolacesc/dockyard/commit/6b0792766c31a0deea85a15a4eb4eb01e4e9ff72))
* **persistence:** protect watcher state directories ([cd2874b](https://github.com/barnolacesc/dockyard/commit/cd2874bd5c771c778540da1091541670e08314f2))
* **persistence:** recover agent state watcher ([9444fe9](https://github.com/barnolacesc/dockyard/commit/9444fe97489a150fabeea55a22fc39e2714646e2))
* **persistence:** recover valid setup completion state ([a23633e](https://github.com/barnolacesc/dockyard/commit/a23633e623fc25a0809310985aa8c3be16f2bd92))
* **persistence:** recover worktree HEAD watchers ([1a26277](https://github.com/barnolacesc/dockyard/commit/1a262772fa0afd8f2fbedb6857e5b5ee0eee183a))
* **port-detection:** bound run-state cache reads ([08ec8b3](https://github.com/barnolacesc/dockyard/commit/08ec8b33781b5ea406a1dcf5eeaa071954c1ebd6))
* **port-detection:** bound run-state cache reads ([e389ea0](https://github.com/barnolacesc/dockyard/commit/e389ea03a78bbf9aaf216975f6c5edecceebdc43))
* **port-detection:** contain env port inference ([d75b996](https://github.com/barnolacesc/dockyard/commit/d75b9960a93b54e8529c83a969f173517af64b5e))
* **port-detection:** recover replaced state watcher ([97f62a7](https://github.com/barnolacesc/dockyard/commit/97f62a7a7ac37f5b8f52223d6f05cb15f0f61085))
* re-exec latest self-update script so update-flow fixes apply immediately ([33b3fdb](https://github.com/barnolacesc/dockyard/commit/33b3fdb6c227d8b633f3163e22aba93046046d84))
* re-exec latest self-update script so update-flow fixes apply immediately ([558dc75](https://github.com/barnolacesc/dockyard/commit/558dc758cc5fd215906eacdf37cc0f478cf0ff91))
* **run-state:** reject stale process snapshots ([ee6675a](https://github.com/barnolacesc/dockyard/commit/ee6675ad9779f0d80c8800c06243d98748046f2a))
* **run-state:** reject stale process snapshots ([2a6014e](https://github.com/barnolacesc/dockyard/commit/2a6014efea9a64c5ce5deab5e72e96633092d65e))
* scope tour run-start signal and harden controller ([d153e26](https://github.com/barnolacesc/dockyard/commit/d153e26099062e928101b1f680a6bb9001eface5))
* **scripts:** contain project config resolution ([b4a4405](https://github.com/barnolacesc/dockyard/commit/b4a4405f2d15e1c3d7c980c0c545dfdabb85f907))
* **setup:** drain output before completion ([4868c8a](https://github.com/barnolacesc/dockyard/commit/4868c8af95ba9a643c7ae7726e0cccf223d73cc8))
* **sidebar:** preserve selected workstream contrast ([2f8c244](https://github.com/barnolacesc/dockyard/commit/2f8c2440e0a91b04ba67bb556998a0d1501b805e))
* **sidebar:** preserve selected workstream contrast ([a76f42e](https://github.com/barnolacesc/dockyard/commit/a76f42e8908170700adcf20bde0eb80ee8194409))
* **stack-detection:** contain metadata reads ([6042b61](https://github.com/barnolacesc/dockyard/commit/6042b61a24a074eddf48ba5ecf692629b8cf6178))
* **stack:** bound manifest inspection reads ([ab35250](https://github.com/barnolacesc/dockyard/commit/ab352503d556dc59612b9cf9a5edc7392987d0bc))
* **tests:** pass workstreamID in PortDetectorWatcherTests snapshots ([5961a70](https://github.com/barnolacesc/dockyard/commit/5961a70a17dccac1dd2446ef37c4eeef5300ea95))
* **tmux:** bound cached configuration reads ([f4ed23a](https://github.com/barnolacesc/dockyard/commit/f4ed23a23899f20baf6bd7b5c709f86ef616c03b))
* **tmux:** preserve sessions across app restarts ([4bf0150](https://github.com/barnolacesc/dockyard/commit/4bf0150146c0ffb66e81b9c56c53271682e7a245))
* **tmux:** protect diagnostic cache permissions ([49ff869](https://github.com/barnolacesc/dockyard/commit/49ff869ac4f4b17ec2becf36c94ef95ba084b1ed))
* **tmux:** protect diagnostic cache permissions ([12200ab](https://github.com/barnolacesc/dockyard/commit/12200ab1222b5130743c8a0f9476399dd449d738))
* **tmux:** restore session persistence across app restarts ([99b68df](https://github.com/barnolacesc/dockyard/commit/99b68dfb91afbb80c2a48f0c20b3f0aa3cfd4f9e))
* **tools:** bound login shell path discovery ([8ac3c40](https://github.com/barnolacesc/dockyard/commit/8ac3c40e77f4c67322216202781ef53429ec5233))
* **tools:** bound startup detection probes ([e0f4ec1](https://github.com/barnolacesc/dockyard/commit/e0f4ec1b2bd8dc30f8623a3f5d2ed8071c39f31c))
* **updater:** bound update-check output ([321613f](https://github.com/barnolacesc/dockyard/commit/321613f558384926d203f969048c97ede1a3a91b))
* **usage:** bound Claude transcript parsing ([addd262](https://github.com/barnolacesc/dockyard/commit/addd26209301b0def3a4e8cf8e9044e7de5b34e4))
* **usage:** bound Claude usage probe ([7f7fd40](https://github.com/barnolacesc/dockyard/commit/7f7fd40958dd308008d4de8795347d94719fe6ec))
* **usage:** bound Codex probe IO ([9bdc542](https://github.com/barnolacesc/dockyard/commit/9bdc5422fc5cf30cf6550eb2d7888200115b1b2f))
* worktree triage, prune branches + submodule force-remove, self-update untracked files ([95217cd](https://github.com/barnolacesc/dockyard/commit/95217cd929b757b589acf2e6f1753a719a49dde8))
* **worktree:** bound gitfile indirection reads ([83d6965](https://github.com/barnolacesc/dockyard/commit/83d69653a1d256c197081f0b3aae6b7f42ed93da))
* **worktree:** refuse unregistered purge targets ([d465b3e](https://github.com/barnolacesc/dockyard/commit/d465b3e14803770dd4eb1c2b8195a2e5256acf56))
* **worktree:** refuse unregistered purge targets ([da5d734](https://github.com/barnolacesc/dockyard/commit/da5d734251076d413cdddaaf7100017a16af401e))


### Miscellaneous

* integrate audited open pull requests ([28422ea](https://github.com/barnolacesc/dockyard/commit/28422ea5fa46bb7c9465d91c354e3417da9a0887))
* merge main and resolve localization conflicts ([a2c8e35](https://github.com/barnolacesc/dockyard/commit/a2c8e352eece12e5db106f6a44b9389f764fbf70))
* merge reviewed openclaw PRs [#79](https://github.com/barnolacesc/dockyard/issues/79)–[#107](https://github.com/barnolacesc/dockyard/issues/107) ([2a92c7e](https://github.com/barnolacesc/dockyard/commit/2a92c7ebb8963f991bceecfd431d22be162c2c04))
* remove Barcelona motto from website footer and unused app strings ([1ade116](https://github.com/barnolacesc/dockyard/commit/1ade11615dba082063eb9e5029a3054a105abd29))


### Documentation

* lead README with install/usage, remove Barcelona motto ([ceeea08](https://github.com/barnolacesc/dockyard/commit/ceeea0811d385396f497632469a705b184a13953))
* note release-please CI approval quirk in TODO ([393d162](https://github.com/barnolacesc/dockyard/commit/393d1625640bf8af476aad73331d0d2f7d0bea17))
* note release-please CI approval quirk in TODO ([1c1c4b2](https://github.com/barnolacesc/dockyard/commit/1c1c4b26db9a980b9cdf1aa600ebcb3da0a9af7d))
* **readme:** consolidate install instructions at top, drop motto footer ([05ef2e5](https://github.com/barnolacesc/dockyard/commit/05ef2e520f038bf138ecba7e698e717facf99d1c))
* **roadmap:** add Herdr runtime direction ([a82965f](https://github.com/barnolacesc/dockyard/commit/a82965f87456db782fef3fe833e25fedbf9d5b29))
* **roadmap:** align Dockyard with Orca insights ([eca59d8](https://github.com/barnolacesc/dockyard/commit/eca59d8f2b099d54f44e076bbafa66f5b8dc2563))
* **roadmap:** clarify tmux regression scope ([18227f7](https://github.com/barnolacesc/dockyard/commit/18227f7361365c9ea0fc5b8b615c0ee218940076))
* **roadmap:** link bounded gitfile review ([14a6b77](https://github.com/barnolacesc/dockyard/commit/14a6b7731850e9aa1ac73648d566f09b047165f4))
* **roadmap:** link browser state review ([df351b9](https://github.com/barnolacesc/dockyard/commit/df351b93038fe9a9e0874ef5ae44b2a9ed64d8bb))
* **roadmap:** link cache migration review ([02e0be9](https://github.com/barnolacesc/dockyard/commit/02e0be9aa55ce527e8bfc3fc5ca1c03b53e3075f))
* **roadmap:** link Codex probe review ([67c9783](https://github.com/barnolacesc/dockyard/commit/67c9783efba2b5138bf136e56c10499c090403a3))
* **roadmap:** link description metadata review ([250457c](https://github.com/barnolacesc/dockyard/commit/250457cef49a8a71ab325f95f3ba629f64f27338))
* **roadmap:** link editor read hardening ([3e6db69](https://github.com/barnolacesc/dockyard/commit/3e6db6995c949e663aed18e8b964a5a6bddb257b))
* **roadmap:** link helper verification review ([a6f318c](https://github.com/barnolacesc/dockyard/commit/a6f318cf7c7be8b486fdc21de1fadde370a1db93))
* **roadmap:** link issue preview review ([ed98b44](https://github.com/barnolacesc/dockyard/commit/ed98b44c62f717482cfc0dc41f0a811a940863a3))
* **roadmap:** link launch log retention review ([6a5d8cb](https://github.com/barnolacesc/dockyard/commit/6a5d8cb5edf1144e01e231793f0586a42fcd605e))
* **roadmap:** link login shell probe review ([e25f2d2](https://github.com/barnolacesc/dockyard/commit/e25f2d2ed4b39c600570e027d9df0fa140419b11))
* **roadmap:** link merged PR classification review ([a80a496](https://github.com/barnolacesc/dockyard/commit/a80a496e97f918bdd9bff615f17b382ea2e6554c))
* **roadmap:** link Monaco resource review ([1b7da71](https://github.com/barnolacesc/dockyard/commit/1b7da71c83b30bb5999666a2de7e6aeb42b1cad2))
* **roadmap:** link power features review ([dc4f5f9](https://github.com/barnolacesc/dockyard/commit/dc4f5f9e3736842250547ed271f22e04c3622cd9))
* **roadmap:** link push output review ([874848a](https://github.com/barnolacesc/dockyard/commit/874848a95918f36ccfb87da02c15d23cb52e5890))
* **roadmap:** link R47 review ([3a4031a](https://github.com/barnolacesc/dockyard/commit/3a4031ad1ab62bf8aacc47c77bb196b55d154d45))
* **roadmap:** link R56 review ([87092c3](https://github.com/barnolacesc/dockyard/commit/87092c3f9c5d01a47ccc9148565baab64eba2685))
* **roadmap:** link R58 review ([4aa4817](https://github.com/barnolacesc/dockyard/commit/4aa4817edb251e34c5f99c40407c64b8ee30ad1e))
* **roadmap:** link run-state review ([d18bd04](https://github.com/barnolacesc/dockyard/commit/d18bd04a368fa700de9a8c273aaebf563299c90b))
* **roadmap:** link run-state validation PR ([4dd7d8f](https://github.com/barnolacesc/dockyard/commit/4dd7d8f6e20550fc160137d3d21828892b9abc34))
* **roadmap:** link subagent status review ([569bd4c](https://github.com/barnolacesc/dockyard/commit/569bd4c81d092567d030c24b4219f483561453df))
* **roadmap:** link unified-log snapshot review ([f62a46e](https://github.com/barnolacesc/dockyard/commit/f62a46e0154dd2ec2d563efe0d2d87b54495627b))
* **roadmap:** link workspace tabs tour review ([3ee77a4](https://github.com/barnolacesc/dockyard/commit/3ee77a48327b12f4676b1f127bbd87f3bfc7c575))
* **roadmap:** link worktree purge review ([7666469](https://github.com/barnolacesc/dockyard/commit/7666469113a2df6bc86c556698d074238971571c))
* **roadmap:** mark browser state CI green ([94e05bc](https://github.com/barnolacesc/dockyard/commit/94e05bc2164d622bf0087c3de6ad0ac5e8c40bbd))
* **roadmap:** reconcile document containment work ([ce57b45](https://github.com/barnolacesc/dockyard/commit/ce57b45f0e603ef39b2f483e4eb03751b2d8da7c))
* **roadmap:** reconcile tmux PR blocker ([07b94a8](https://github.com/barnolacesc/dockyard/commit/07b94a88c96d4fbccc591ef4c4910f1846f2bbb5))
* **roadmap:** record agent watcher recovery PR ([db2bedc](https://github.com/barnolacesc/dockyard/commit/db2bedcf922f194170cb8b04be86c7023b758ce5))
* **roadmap:** record bounded GitHub probes ([f6598dc](https://github.com/barnolacesc/dockyard/commit/f6598dcbefb7fa3af7643a8d0e3b1578670afbeb))
* **roadmap:** record bounded tool probes ([604c3aa](https://github.com/barnolacesc/dockyard/commit/604c3aa37e2bb4b8f72bf41efe17332b0f649368))
* **roadmap:** record browser state CI ([63d1c15](https://github.com/barnolacesc/dockyard/commit/63d1c153ecd1633642feec3178cc8967f548711e))
* **roadmap:** record browser state CI ([4b127a9](https://github.com/barnolacesc/dockyard/commit/4b127a90f56f3141b95b76669dc5418c046aebb2))
* **roadmap:** record browser state PR ([b4d1e11](https://github.com/barnolacesc/dockyard/commit/b4d1e11f9fa299ac7dd8068207da1692280392ac))
* **roadmap:** record cache migration CI evidence ([0cee878](https://github.com/barnolacesc/dockyard/commit/0cee87855169bc12369601d83d3097e39d04a7a3))
* **roadmap:** record CI approval blocker ([933e275](https://github.com/barnolacesc/dockyard/commit/933e2759d3f08fecc5feefb20a22861a74dc8939))
* **roadmap:** record Claude transcript CI ([ca2c86b](https://github.com/barnolacesc/dockyard/commit/ca2c86b9ae1b7a7c7643d3abf4586e2e23c1f16a))
* **roadmap:** record Claude usage probe CI ([50422e8](https://github.com/barnolacesc/dockyard/commit/50422e8ee90e5dc9d362aeb65228292b4d81091b))
* **roadmap:** record Codex probe CI ([cd98e15](https://github.com/barnolacesc/dockyard/commit/cd98e15b75f000e2e61c18bc3a19c2f3aaf8324e))
* **roadmap:** record description metadata CI ([fa722e2](https://github.com/barnolacesc/dockyard/commit/fa722e2112244eebbc97199bf4f52257e8b10182))
* **roadmap:** record editor containment evidence ([9a5f3b1](https://github.com/barnolacesc/dockyard/commit/9a5f3b10c5a6f6516774f26a8935dd5927e33b2e))
* **roadmap:** record editor containment PR ([76dee1f](https://github.com/barnolacesc/dockyard/commit/76dee1fa0859f7c203fad83be82887c109297a47))
* **roadmap:** record editor read CI ([63a531e](https://github.com/barnolacesc/dockyard/commit/63a531eaefee1ec41f7cf3732d47e1e2dd565195))
* **roadmap:** record editor save CI evidence ([8e214f1](https://github.com/barnolacesc/dockyard/commit/8e214f1eba4736ec9dc41c10445a6a0718728e5c))
* **roadmap:** record editor save pull request ([41e8f97](https://github.com/barnolacesc/dockyard/commit/41e8f979ba8bf48326515d473d016d532bf1e6ec))
* **roadmap:** record gitfile reader CI ([cd771d3](https://github.com/barnolacesc/dockyard/commit/cd771d38f335fadb06f5c7b75add00e3c2239801))
* **roadmap:** record helper verification CI ([5566692](https://github.com/barnolacesc/dockyard/commit/55666925e0ce2acf85f596ba1d281ae6c8c2e004))
* **roadmap:** record home path boundary PR ([2224027](https://github.com/barnolacesc/dockyard/commit/22240270bfb6ffbd443dc7188bdde02662f8ce26))
* **roadmap:** record issue preview CI ([d52722a](https://github.com/barnolacesc/dockyard/commit/d52722acad4c533fa9d9f8e2d4e28ed4b669a183))
* **roadmap:** record July 27 CI blocker ([5320ef8](https://github.com/barnolacesc/dockyard/commit/5320ef8ab1f82642526aa0f7532f221d9195b1e9))
* **roadmap:** record launch log retention CI ([02150b4](https://github.com/barnolacesc/dockyard/commit/02150b46f67b23bf06ddb51edd25d15a563e5591))
* **roadmap:** record launch-log CI evidence ([b7dae0c](https://github.com/barnolacesc/dockyard/commit/b7dae0c37bca4f85cd1042cac27af9f353ced9d4))
* **roadmap:** record launch-log privacy PR ([b7bfb29](https://github.com/barnolacesc/dockyard/commit/b7bfb293455381ca58563b507dd4803f8dcd78a4))
* **roadmap:** record localization drift PR ([7ef4fc7](https://github.com/barnolacesc/dockyard/commit/7ef4fc7498ad86a9d18feb771dc7051058ea53f0))
* **roadmap:** record login shell probe CI ([0e8726d](https://github.com/barnolacesc/dockyard/commit/0e8726ddb7eea1efcd5f51b02efe0cbb6ab0cef2))
* **roadmap:** record merged PR status CI ([cd15095](https://github.com/barnolacesc/dockyard/commit/cd1509530101c8bb2f0e2f8b31a23effadc096bb))
* **roadmap:** record Monaco containment PR ([532f37b](https://github.com/barnolacesc/dockyard/commit/532f37b5b79ecb0616b078949cf412e73e6a9683))
* **roadmap:** record Monaco resource CI ([693f48e](https://github.com/barnolacesc/dockyard/commit/693f48ec918e7828e507c306fb4c544d537909b2))
* **roadmap:** record native CI blocker ([4f1ce65](https://github.com/barnolacesc/dockyard/commit/4f1ce65c14c37b2c83009e903c0cfe891341b8d9))
* **roadmap:** record native validation ([a3a59b8](https://github.com/barnolacesc/dockyard/commit/a3a59b88c53f1be69741f0a96ca7163ec3b3b6e2))
* **roadmap:** record native watcher checks ([72d1d5e](https://github.com/barnolacesc/dockyard/commit/72d1d5e51cc25f0b734421c6cceeeacb819c05b8))
* **roadmap:** record OpenCode CI evidence ([95ea04e](https://github.com/barnolacesc/dockyard/commit/95ea04ecb8f8262d4f56e834e127782b44ec2448))
* **roadmap:** record OpenCode contract PR ([c04a5f3](https://github.com/barnolacesc/dockyard/commit/c04a5f307f7359a46cf9904681d0bc4d3fa48721))
* **roadmap:** record port watcher CI evidence ([2459a58](https://github.com/barnolacesc/dockyard/commit/2459a58aab55ceebdd214249ad96914f734b3a50))
* **roadmap:** record port watcher pull request ([ee64b35](https://github.com/barnolacesc/dockyard/commit/ee64b35d889609fa942a7747e9d2b0cbdefdfd97))
* **roadmap:** record power features CI evidence ([da3f68f](https://github.com/barnolacesc/dockyard/commit/da3f68f0fddaf355fd300cef39b956bb6c3687ee))
* **roadmap:** record push output CI ([652d9dd](https://github.com/barnolacesc/dockyard/commit/652d9dd91a9a9184594e95d672d61bbd0ee806a7))
* **roadmap:** record R20 native evidence ([f40847a](https://github.com/barnolacesc/dockyard/commit/f40847af4231adcb5c0caad7b26e2e13961306e4))
* **roadmap:** record R20 review state ([9718872](https://github.com/barnolacesc/dockyard/commit/9718872cb0fd9d3560c8378fa33c1b86405320f5))
* **roadmap:** record R47 native evidence ([71e19b3](https://github.com/barnolacesc/dockyard/commit/71e19b3e7f29f14d3d16f3e81ed57dd980431b60))
* **roadmap:** record R49 native evidence ([1694c3f](https://github.com/barnolacesc/dockyard/commit/1694c3f7a1fe40e8b152c1e0cca499e8351bec9e))
* **roadmap:** record R53 CI evidence ([60eba84](https://github.com/barnolacesc/dockyard/commit/60eba8402a11b0b5cb83d10008d1b10f792b3113))
* **roadmap:** record R53 review state ([58f3707](https://github.com/barnolacesc/dockyard/commit/58f37071e8ea1b21a5ad64ad0a6d4a16d1fcca2d))
* **roadmap:** record R56 CI evidence ([0f68022](https://github.com/barnolacesc/dockyard/commit/0f680221c29672115e33d013e9570aa86f83eaee))
* **roadmap:** record R57 CI evidence ([8b9dbfb](https://github.com/barnolacesc/dockyard/commit/8b9dbfb435f6df9d56d62c0518aef375e4f0fcae))
* **roadmap:** record R58 CI evidence ([253c6d4](https://github.com/barnolacesc/dockyard/commit/253c6d474cab601228780947bc88dfebfcb09ded))
* **roadmap:** record run-state CI evidence ([20ac7b5](https://github.com/barnolacesc/dockyard/commit/20ac7b59d28605df1a707c06f465599a9be00c55))
* **roadmap:** record script containment CI ([ce548f1](https://github.com/barnolacesc/dockyard/commit/ce548f14cb43e14f7c8114711788022409a3044e))
* **roadmap:** record script containment PR ([c28a246](https://github.com/barnolacesc/dockyard/commit/c28a246f7e6af7401d38e5442a84e32a8fa1a3d9))
* **roadmap:** record sidebar contrast PR ([8615b37](https://github.com/barnolacesc/dockyard/commit/8615b37d83036cfe5e884c5748e0abe5508850f4))
* **roadmap:** record stack detection CI ([4ea6fae](https://github.com/barnolacesc/dockyard/commit/4ea6faef7aff39935c04fbc42f26f99d7d32eb8e))
* **roadmap:** record stack metadata containment ([2b9f4f0](https://github.com/barnolacesc/dockyard/commit/2b9f4f0aaaade474f9c30a374392631c8fc6d480))
* **roadmap:** record state privacy pull request ([f522f3a](https://github.com/barnolacesc/dockyard/commit/f522f3a70f7776220047035b54b87656237fcfe9))
* **roadmap:** record subagent status CI ([cb978e2](https://github.com/barnolacesc/dockyard/commit/cb978e2dc69c468fcb2cefd7c092dd08c437afc2))
* **roadmap:** record tab snapshot recovery ([e74ca2d](https://github.com/barnolacesc/dockyard/commit/e74ca2ded3cf1d5112f300e1fee809c0f7193a65))
* **roadmap:** record tmux diagnostics CI evidence ([bc012bd](https://github.com/barnolacesc/dockyard/commit/bc012bdfe0414e74c36ce01b6ac05558c8ab19c2))
* **roadmap:** record tmux persistence PR ([900e40d](https://github.com/barnolacesc/dockyard/commit/900e40d7785001043f29508487b68bf4632b91b4))
* **roadmap:** record tool probe CI ([e18dd7e](https://github.com/barnolacesc/dockyard/commit/e18dd7ea873c3f6575d29cdce4b793c9d98c1e46))
* **roadmap:** record transient CI failure ([4428d3e](https://github.com/barnolacesc/dockyard/commit/4428d3e5305b60005d77160bf5f87a0e74afdd90))
* **roadmap:** record unified-log CI evidence ([622bb08](https://github.com/barnolacesc/dockyard/commit/622bb08266d5be794add57a99b3fa5ef745bdd32))
* **roadmap:** record unrelated CI flake ([1c65c55](https://github.com/barnolacesc/dockyard/commit/1c65c553adb76d733188fc5296cfa5eb952ba73f))
* **roadmap:** record unrelated native test flake ([7b711ed](https://github.com/barnolacesc/dockyard/commit/7b711ed125b67eaffbe0a46e3af261c1b3c1ff4d))
* **roadmap:** record workspace tour CI evidence ([4e97688](https://github.com/barnolacesc/dockyard/commit/4e97688834a0d10636bf0324fe737147a85717db))
* **roadmap:** record worktree purge CI ([1068139](https://github.com/barnolacesc/dockyard/commit/1068139905835475f3d783d3855eba0bc4f7e75a))
* **roadmap:** record worktree watcher PR ([2a3c88e](https://github.com/barnolacesc/dockyard/commit/2a3c88e667950f4ed0f73a4c1d9853a21f0cbe3c))
* **roadmap:** refresh pending PR evidence ([9d873bb](https://github.com/barnolacesc/dockyard/commit/9d873bba9ff8d8f79ad619ceff247eebd29225e2))
* **roadmap:** select private browser state ([2ddc4ec](https://github.com/barnolacesc/dockyard/commit/2ddc4ece5688d274373b2095cff266f2879cdb15))
* **roadmap:** specify quiet bottom statusline ([eaf0a9d](https://github.com/barnolacesc/dockyard/commit/eaf0a9daac62cb0a14bd43cdaca6943f40063b6c))


### CI/CD

* **localization:** validate bundle membership ([bbcba97](https://github.com/barnolacesc/dockyard/commit/bbcba970f5f7aa265ec32ef8bec3eb8534b6aaea))
* **localization:** validate bundle resource membership ([d782d72](https://github.com/barnolacesc/dockyard/commit/d782d728e47055e9ed262debf6c45711331fbf81))
* **localization:** validate privacy prompt parity ([d3068a8](https://github.com/barnolacesc/dockyard/commit/d3068a8edc417d6d6c0e7c8e0423fb9880ea489a))
* **localization:** validate privacy prompt parity ([08012ae](https://github.com/barnolacesc/dockyard/commit/08012ae9a6a1c50b41889af85bb7c6d3a2ddfb56))
* prevent new localization key drift ([d36ceaf](https://github.com/barnolacesc/dockyard/commit/d36ceafab1d3b9f381f5dac94b7673c68244b7f4))
* verify bundled helper integrity ([677b8ce](https://github.com/barnolacesc/dockyard/commit/677b8ce51e4855d9a9fbd7e22ec3be66d26f101d))
* verify bundled helper integrity ([cb332cd](https://github.com/barnolacesc/dockyard/commit/cb332cd7de2e313fa1517d5129a763de77afd6c6))

## [0.2.1](https://github.com/barnolacesc/dockyard/compare/v0.2.0...v0.2.1) (2026-07-11)


### Miscellaneous

* remove all sponsor links and pages ([1caa0e8](https://github.com/barnolacesc/dockyard/commit/1caa0e8f918b3f1e751f0a2c852db354e3d5f51f))
* remove all sponsor links and pages ([3e37f8c](https://github.com/barnolacesc/dockyard/commit/3e37f8c66b330250ee06c5b525f1031408bd63ff))


### Documentation

* check off homebrew tap in fork-separation TODO ([dbbc25a](https://github.com/barnolacesc/dockyard/commit/dbbc25a6839f7c3233908fb398d3164e420956d6))
* check off homebrew tap in fork-separation TODO ([917c2c4](https://github.com/barnolacesc/dockyard/commit/917c2c475048bb857cf4611077b6e117f3542f80))


### CI/CD

* add CodeQL, Dependabot, and SHA-pin remaining actions (VRA phase 3) ([508ae7a](https://github.com/barnolacesc/dockyard/commit/508ae7a37a37feff2984eb6f25a57a7bbf181e54))
* extend CodeQL to actions/javascript, tune Dependabot (issue [#48](https://github.com/barnolacesc/dockyard/issues/48) phase 3) ([a05abc6](https://github.com/barnolacesc/dockyard/commit/a05abc6cba4dd731b5b1a726014188430e472975))

## [0.2.0](https://github.com/barnolacesc/dockyard/compare/v0.1.75...v0.2.0) (2026-07-11)


### ⚠ BREAKING CHANGES

* remove telemetry entirely

### Features

* add activity indicators and compact sidebar layout ([#406](https://github.com/barnolacesc/dockyard/issues/406)) ([e5fcb7e](https://github.com/barnolacesc/dockyard/commit/e5fcb7ee83c61e6eed3e8aa0456c1e9610738364)), closes [#399](https://github.com/barnolacesc/dockyard/issues/399)
* add anonymous usage telemetry via self-hosted Umami ([#186](https://github.com/barnolacesc/dockyard/issues/186)) ([392848c](https://github.com/barnolacesc/dockyard/commit/392848cfa8da966016f01bf7cc502f08ef59671f))
* add cmd-hold shortcut hints ([57dd20f](https://github.com/barnolacesc/dockyard/commit/57dd20f7dbf908d94098ba06708a4244c1fc978f))
* add cmd-hold shortcut hints ([7871497](https://github.com/barnolacesc/dockyard/commit/7871497274d83fdfb921c94a1c9bcae003a97cfa))
* add Cmd+R / Cmd+Shift+R browser reload shortcuts ([d4b8841](https://github.com/barnolacesc/dockyard/commit/d4b88410698eac9e4d80be30dffe0335a55f9cda))
* add codex usage meter to sidebar with provider auto-switching ([0a0a7f8](https://github.com/barnolacesc/dockyard/commit/0a0a7f8d955a06ca9a3877ff8b8635b0e81308f4))
* add codex workstream status hooks ([d740a2a](https://github.com/barnolacesc/dockyard/commit/d740a2a5403ac3b8b920798e06805a7372167814))
* add codex workstream status hooks ([4a2bf84](https://github.com/barnolacesc/dockyard/commit/4a2bf84ed54a58805f045439ed67857c0685c42d))
* add emdash config support, FF_DEFAULT_BRANCH, and compatibility env var aliases ([#367](https://github.com/barnolacesc/dockyard/issues/367)) ([1bd820c](https://github.com/barnolacesc/dockyard/commit/1bd820c20e85f04b20c649764ce3f2670c590233))
* add file editor with Monaco integration ([#389](https://github.com/barnolacesc/dockyard/issues/389)) ([969d5c1](https://github.com/barnolacesc/dockyard/commit/969d5c10e6d9f0b2f5405ed48e5f1b582ca20e8f))
* add file-based logging for setup, run, and teardown scripts ([#198](https://github.com/barnolacesc/dockyard/issues/198)) ([949cf67](https://github.com/barnolacesc/dockyard/commit/949cf674bf60aba5b57d01bddf667ef39bd0ef64))
* add German (de) localization for app and website ([#383](https://github.com/barnolacesc/dockyard/issues/383)) ([20d82a8](https://github.com/barnolacesc/dockyard/commit/20d82a8bf871d281ab2abf7bfcb7d8a775a39227))
* add git stats to Info tab (commits ahead, uncommitted, base, worktree age) ([708e009](https://github.com/barnolacesc/dockyard/commit/708e0099cb461a79d9a61a51a97d771744025d64))
* add global workstream cycling via Ctrl+Tab ([b8e2ed5](https://github.com/barnolacesc/dockyard/commit/b8e2ed50452a67399069e333aace7648a4d36a03))
* add global workstream cycling via Ctrl+Tab ([b8e2ed5](https://github.com/barnolacesc/dockyard/commit/b8e2ed50452a67399069e333aace7648a4d36a03))
* add global workstream cycling via Ctrl+Tab ([0620ad6](https://github.com/barnolacesc/dockyard/commit/0620ad6ac046556d969e32b8612efb685cb9f31f))
* add in-app logs window ([84cbb12](https://github.com/barnolacesc/dockyard/commit/84cbb1225a8a7eb8eabc4d0653020a6890d1fa85))
* add in-app logs window ([8d78a9d](https://github.com/barnolacesc/dockyard/commit/8d78a9d6e72835279da76a7454cb8c941685e4d9))
* add keyboard-driven split pane (Cmd+Shift+T/B/Return toggles) ([585c67a](https://github.com/barnolacesc/dockyard/commit/585c67aa1b5ce22278c10a0841363f29c827cbdd))
* add launch at login toggle in Settings ([#227](https://github.com/barnolacesc/dockyard/issues/227)) ([6c5dd43](https://github.com/barnolacesc/dockyard/commit/6c5dd43e957001e675a9ba4ebb5fa92ab1744baa)), closes [#224](https://github.com/barnolacesc/dockyard/issues/224)
* add Open on GitHub button for projects with GitHub remotes ([#330](https://github.com/barnolacesc/dockyard/issues/330)) ([9c7c7f5](https://github.com/barnolacesc/dockyard/commit/9c7c7f5dcd28c12059c16018b6d0f483d4bc175c))
* add opencode and gemini to selectable coding CLIs ([cd7cb0b](https://github.com/barnolacesc/dockyard/commit/cd7cb0b82f7ebebfbe4daea1b9ecbf2ef33f48f6))
* add per-workstream bypass-permissions toggle ([3ad62ef](https://github.com/barnolacesc/dockyard/commit/3ad62ef883f71602085c7dabdd33fd9add1c5775))
* add per-workstream bypass-permissions toggle ([6739253](https://github.com/barnolacesc/dockyard/commit/6739253ca62b165913cf0b0107a24304be77493f))
* add per-workstream coding agent selection ([c8c1740](https://github.com/barnolacesc/dockyard/commit/c8c1740353e9eb02c8471696dea353000005b890))
* add per-workstream coding agent selection ([a9a6bde](https://github.com/barnolacesc/dockyard/commit/a9a6bde10032f04ec3f916f8f515a8a595a8086a))
* add Reveal in Finder and Open in External Terminal to sidebar context menus ([#310](https://github.com/barnolacesc/dockyard/issues/310)) ([775e188](https://github.com/barnolacesc/dockyard/commit/775e188b4b85706e59ed70e6782dca4e7b0aef1c))
* add script approval sheet ([ab31a71](https://github.com/barnolacesc/dockyard/commit/ab31a7199676d7cc8d72a3013df1f600791899b6))
* add ScriptTrustStore for per-project script approval ([191a8cc](https://github.com/barnolacesc/dockyard/commit/191a8cc670e36a2720def36ed47a5751b5d24756))
* add selectable coding CLI support ([ee0858c](https://github.com/barnolacesc/dockyard/commit/ee0858cf4a65f354a5934662b4e6e80d51269a5a))
* add setting to restrict agent filesystem writes to worktree ([#358](https://github.com/barnolacesc/dockyard/issues/358)) ([188d1ec](https://github.com/barnolacesc/dockyard/commit/188d1ecc1bf80fe6f7b201dcb2b6a66a7b204a13))
* add terminal editor setting ([519eb79](https://github.com/barnolacesc/dockyard/commit/519eb793e6d95eee92263e853b7fe89575a766c5))
* add terminal editor setting (open nvim instead of Monaco) ([77dc619](https://github.com/barnolacesc/dockyard/commit/77dc6197f15881dc04039b610876c9ba5d31713c))
* add UI polish design foundation ([0a7be65](https://github.com/barnolacesc/dockyard/commit/0a7be659440d35da176d245886f03763f34d618d))
* add usage meter provider selection ([75d1bfa](https://github.com/barnolacesc/dockyard/commit/75d1bfa4b31d6319cc49031bd6a1fb1b7ece89e7))
* add workstream stage pills ([4d72042](https://github.com/barnolacesc/dockyard/commit/4d7204242277dc51e8a0f5cde698457202cf5c39))
* add workstream stage pills ([b2bf503](https://github.com/barnolacesc/dockyard/commit/b2bf50326cdc345f080e055ea3fa4c5204f23568))
* adopt existing worktrees as workstreams and enrich worktree status ([#313](https://github.com/barnolacesc/dockyard/issues/313)) ([7f09a3f](https://github.com/barnolacesc/dockyard/commit/7f09a3f4074e802478e4a67be10e551456a179b6))
* **agent:** support dangerous permission modes ([5583f48](https://github.com/barnolacesc/dockyard/commit/5583f4823eafd5cdea22b164fe9f2bd8cd5309b5))
* **agent:** support dangerous permission modes ([4df929e](https://github.com/barnolacesc/dockyard/commit/4df929ea7b0fe536fd491cd4393338aa239b11c2))
* **agent:** write state files via claude code hooks ([a56bb6c](https://github.com/barnolacesc/dockyard/commit/a56bb6c1a97839eaaa1ce0a91b045f028aef3e48))
* auto-detect venv on PATH and infer port from .env and run command flags ([1fcfd0d](https://github.com/barnolacesc/dockyard/commit/1fcfd0d7b45c8b0d77976636628d9e2c91ef7923))
* auto-fetch origin/main before worktree creation ([#257](https://github.com/barnolacesc/dockyard/issues/257)) ([cfa8dc6](https://github.com/barnolacesc/dockyard/commit/cfa8dc640decdad5d7816f6a3826f79c5370885a)), closes [#253](https://github.com/barnolacesc/dockyard/issues/253)
* background fetch of origin default branch every 2 minutes ([#320](https://github.com/barnolacesc/dockyard/issues/320)) ([cd73dc5](https://github.com/barnolacesc/dockyard/commit/cd73dc5dd8b7ed722e420001834ed1ce8729ffed))
* **browser:** add microphone and camera capture permission support ([2c9fb53](https://github.com/barnolacesc/dockyard/commit/2c9fb53d70b43fc49256a99a14b256668910c0c3))
* **browser:** embedded-browser state bridge for agent inspection ([58d2859](https://github.com/barnolacesc/dockyard/commit/58d28596a911e483dd9dc757a0a7f09b62729da4))
* **browser:** enable microphone capture in embedded WKWebView ([6742a49](https://github.com/barnolacesc/dockyard/commit/6742a49905b03396c56d7c613880aa4dbed9078f))
* **browser:** launch external Chromium browsers with CDP debugger ([41b86da](https://github.com/barnolacesc/dockyard/commit/41b86da0f8f379223dbd86311fc4f5e3141044ea))
* clear out TODO — sidebar, Cmd+N, Sparkle UI, browser bridge, splits ([3b4f26f](https://github.com/barnolacesc/dockyard/commit/3b4f26f2a07c5fe213fc6645030b70a33978cb93))
* Cmd+Click opens links in external browser and fix HTTP redirects ([#331](https://github.com/barnolacesc/dockyard/issues/331)) ([599253a](https://github.com/barnolacesc/dockyard/commit/599253a66066cc1ae4b586a3d04392bc7d9f7db2))
* collapse doc tabs by default and pin to bottom of info views ([#315](https://github.com/barnolacesc/dockyard/issues/315)) ([7c38c6e](https://github.com/barnolacesc/dockyard/commit/7c38c6eb55c50c947a4b07143e35c0cff26e8974))
* **commands:** plumb settingsPath through Claude agent command ([e7ba89b](https://github.com/barnolacesc/dockyard/commit/e7ba89be6158f15bfb506b35bab10c2194f8c6b0))
* consolidate GitHub actions into contextual dropdown ([#405](https://github.com/barnolacesc/dockyard/issues/405)) ([fbfaabf](https://github.com/barnolacesc/dockyard/commit/fbfaabff259af0a4e9dd8082131b803b7016f7ee)), closes [#398](https://github.com/barnolacesc/dockyard/issues/398)
* credit contributors in release changelog entries ([#410](https://github.com/barnolacesc/dockyard/issues/410)) ([47817e9](https://github.com/barnolacesc/dockyard/commit/47817e954a90c0bf3b59004341a9986e2d4bf9ba))
* daily-driver polish (trust fixes, Cmd+N, sidebar density, usage meter) ([2bf43ba](https://github.com/barnolacesc/dockyard/commit/2bf43baa048e3f0e9fff8b940642570834c39576))
* detect merged PRs and show archive prompt for completed workstreams ([#316](https://github.com/barnolacesc/dockyard/issues/316)) ([4c062ad](https://github.com/barnolacesc/dockyard/commit/4c062ad5f7b5d2b0a598058b7a6b1df1df346ddc))
* direct DMG download and styled installer ([#225](https://github.com/barnolacesc/dockyard/issues/225)) ([8fbafdf](https://github.com/barnolacesc/dockyard/commit/8fbafdfd7d1fc3dc0fa3c45de8d943b17d95b3cb))
* display agent-generated task descriptions in sidebar ([#336](https://github.com/barnolacesc/dockyard/issues/336)) ([6bac1fe](https://github.com/barnolacesc/dockyard/commit/6bac1fe9d625cd9710dd58433f9b79a867cca8b8))
* display app version on welcome screen and centralize version access ([#125](https://github.com/barnolacesc/dockyard/issues/125)) ([85d8856](https://github.com/barnolacesc/dockyard/commit/85d8856429c013bd125e94131496b9045eb355c9))
* fetch Codex usage via app-server rate-limits API ([764c4e5](https://github.com/barnolacesc/dockyard/commit/764c4e5014d65f79fa3ce08f0e6071db07c2e515))
* fetch Codex usage via app-server rate-limits API ([1264a7f](https://github.com/barnolacesc/dockyard/commit/1264a7f2e0fb2824bae3abdf10fe4f808fcbf2c0))
* gate setup banner behind script approval; auto-trust edited configs ([232d016](https://github.com/barnolacesc/dockyard/commit/232d01613ca905c35aa8b848f815a442ef9483fe))
* handle ghostty desktop notifications and bell actions ([#264](https://github.com/barnolacesc/dockyard/issues/264)) ([fde32f5](https://github.com/barnolacesc/dockyard/commit/fde32f563e40bb00643dc0721043c774b3b1ef04))
* **helper:** add dy-agent-state binary for Claude Code hooks ([c758adc](https://github.com/barnolacesc/dockyard/commit/c758adc345132f6265c4d5c35a86a250e7ba874c))
* **hooks:** generate per-workstream claude-settings.json ([f4156db](https://github.com/barnolacesc/dockyard/commit/f4156dba8500aa6f8fed5a2b4070e7c31c5d4843))
* improve terminal spawning resilience ([#235](https://github.com/barnolacesc/dockyard/issues/235)) ([8313c13](https://github.com/barnolacesc/dockyard/commit/8313c13a03134c3800248c06a520afa7cee73c2d))
* improve update experience for Homebrew users ([#246](https://github.com/barnolacesc/dockyard/issues/246)) ([c4db1d2](https://github.com/barnolacesc/dockyard/commit/c4db1d2b8fce6d2ca8f6967ac2d1a6d54d810418))
* improvements and fixes for rename, shortcuts, and sidebar credits ([2b23a3d](https://github.com/barnolacesc/dockyard/commit/2b23a3de0356f903b9f1125df5e7be1ea21d34cf))
* **info:** edit .dockyard.json from the Info panel ([0a7cb9a](https://github.com/barnolacesc/dockyard/commit/0a7cb9ae22f270fddc8f04f35d25be08f3fcb864))
* **info:** edit .dockyard.json from the panel ([7ba5c5d](https://github.com/barnolacesc/dockyard/commit/7ba5c5dc016b8042f8b36e096f06eb2615947db0))
* **info:** generate .dockyard.json from detected stack ([6dc40d3](https://github.com/barnolacesc/dockyard/commit/6dc40d32dbac0df8579339a55a0427855be3e41b))
* **info:** generate .dockyard.json from detected stack ([0de8855](https://github.com/barnolacesc/dockyard/commit/0de885578d98e18445a6f2e63a03e7cd381e4e8e))
* localize NS*UsageDescription privacy strings via InfoPlist.strings ([#173](https://github.com/barnolacesc/dockyard/issues/173)) ([98d4358](https://github.com/barnolacesc/dockyard/commit/98d4358733484b8be59a7a001aa73ce0b206438d)), closes [#172](https://github.com/barnolacesc/dockyard/issues/172)
* make run play icons clickable and style center start button ([#328](https://github.com/barnolacesc/dockyard/issues/328)) ([0007372](https://github.com/barnolacesc/dockyard/commit/0007372a18fb6e6a729ec39102602b2340fd8fe2))
* minimize entitlements to apple-events and audio-input ([ee6972e](https://github.com/barnolacesc/dockyard/commit/ee6972e7e5c48e4c06a94a7cabb2b478b52bbc55))
* **models:** add AgentState enum and snapshot store ([a457962](https://github.com/barnolacesc/dockyard/commit/a457962f1e39ffa22bae9ed068c6ce42dbde86ac))
* **models:** add AgentStateStore observable for agent-state files ([42d54c1](https://github.com/barnolacesc/dockyard/commit/42d54c1c052960c81ab42fe5843986dd627ee97a))
* **models:** add AgentStateStore observable for agent-state files ([18c8051](https://github.com/barnolacesc/dockyard/commit/18c80517772397bb253b713f7e9824ec7a27a435))
* parse codex usage status ([5c35bfe](https://github.com/barnolacesc/dockyard/commit/5c35bfe2ecd7132fd9c4c674010b49ce4df2cec5))
* per-workstream debug log files for launches ([#247](https://github.com/barnolacesc/dockyard/issues/247)) ([5c156f5](https://github.com/barnolacesc/dockyard/commit/5c156f5b27d9029d270b71dbd236a7aeab5b7ff0))
* prioritize task description over generated name across all views ([#380](https://github.com/barnolacesc/dockyard/issues/380)) ([45e66d4](https://github.com/barnolacesc/dockyard/commit/45e66d46393ab143aa6ec6fefe60ab8b44cbed7c))
* quick actions, workspace UI improvements, and settings redesign ([#307](https://github.com/barnolacesc/dockyard/issues/307)) ([3842c21](https://github.com/barnolacesc/dockyard/commit/3842c21dd4be4877f82ed35b4e232a42b6c34857))
* **quick-actions:** run Commit and Create PR in the live agent ([e871707](https://github.com/barnolacesc/dockyard/commit/e871707b622746940fd72c5be54364f63b1151d0))
* **quick-actions:** run Commit and Create PR in the live agent ([a5c0748](https://github.com/barnolacesc/dockyard/commit/a5c074836056cfd6ec0eacc7db422328854fff7f))
* redesign workstream info page with native macOS grouped form ([#360](https://github.com/barnolacesc/dockyard/issues/360)) ([6ed3ac9](https://github.com/barnolacesc/dockyard/commit/6ed3ac951944ec612e6afaeb21b7f7c3d97cda2f))
* remove telemetry entirely ([25c1924](https://github.com/barnolacesc/dockyard/commit/25c19241e0bda38a3921f836450615f23197a525))
* reorganize workspace tabs with Info as first tab ([#407](https://github.com/barnolacesc/dockyard/issues/407)) ([83cacaa](https://github.com/barnolacesc/dockyard/commit/83cacaaa6c989e27d70c8a310fb353decb88674d)), closes [#400](https://github.com/barnolacesc/dockyard/issues/400)
* require script approval before automatic setup ([857c5a4](https://github.com/barnolacesc/dockyard/commit/857c5a4708c14afcee6957eed52f6e557ea74841))
* require script approval before starting run script ([0be69e5](https://github.com/barnolacesc/dockyard/commit/0be69e58b549ecf303df2696113ce5979879809c))
* resolve git worktree paths to main repository when adding projects ([#127](https://github.com/barnolacesc/dockyard/issues/127)) ([780f26d](https://github.com/barnolacesc/dockyard/commit/780f26dafed1dc65aaf5fd4f95bca8ad79fb10fc))
* **scripts:** add install command to dev.sh for local updates ([937eb54](https://github.com/barnolacesc/dockyard/commit/937eb54a49dfb23cd793cd7578d4334198fe5022))
* self-relaunching updater + sidebar/Help polish ([24c8ac6](https://github.com/barnolacesc/dockyard/commit/24c8ac66fccfa90aef7592b9879929feff6f46f1))
* **settings:** expose Sparkle auto-update preferences ([101e300](https://github.com/barnolacesc/dockyard/commit/101e3003f861df2fb3c97cc56d8e37ee43763524))
* **settings:** make branch auto-rename true by default and summarize intent proactively ([37441d0](https://github.com/barnolacesc/dockyard/commit/37441d0c265129f7174d7500dfa987afd6ecbd76))
* setup script as blocking gate, tmux restore, menu cleanup ([#382](https://github.com/barnolacesc/dockyard/issues/382)) ([15d74b1](https://github.com/barnolacesc/dockyard/commit/15d74b19c6fbbd8c593e178792d4166fb4a4c7d1))
* **shortcuts:** make Cmd+N default to add-existing-folder ([70b4faf](https://github.com/barnolacesc/dockyard/commit/70b4fafdb771f1b9d90ee3a6acb3727ad4388fd6))
* show activity status icon in project overview worktrees list ([7e7900c](https://github.com/barnolacesc/dockyard/commit/7e7900cce611574e1c302a5d597fcea5afa8debb))
* show changelog in Sparkle update window ([#200](https://github.com/barnolacesc/dockyard/issues/200)) ([3daf92a](https://github.com/barnolacesc/dockyard/commit/3daf92af357e5f69ed804a5f9c388019e21b231b))
* show changelog in Sparkle update window ([#206](https://github.com/barnolacesc/dockyard/issues/206)) ([e32562c](https://github.com/barnolacesc/dockyard/commit/e32562cb719a3a3c674687e47cca89d6fe5bfd90))
* show cumulative changelog in update popover ([#418](https://github.com/barnolacesc/dockyard/issues/418)) ([12caa50](https://github.com/barnolacesc/dockyard/commit/12caa50d83bdcc7e585ec722fd243de1ce8b041d))
* show port indicator in sidebar and title bar ([#119](https://github.com/barnolacesc/dockyard/issues/119)) ([#123](https://github.com/barnolacesc/dockyard/issues/123)) ([cdb1731](https://github.com/barnolacesc/dockyard/commit/cdb1731c8c7b00a231c081a637a314421e540ff4))
* show task description in workstream title subtitle ([#339](https://github.com/barnolacesc/dockyard/issues/339)) ([3b475a9](https://github.com/barnolacesc/dockyard/commit/3b475a9e1de70060033e9257b03c043662e83964))
* show workstream description tooltip on sidebar hover ([#350](https://github.com/barnolacesc/dockyard/issues/350)) ([a89d090](https://github.com/barnolacesc/dockyard/commit/a89d090e42d35786840de2d211693dddbb47a71a))
* **sidebar:** add Claude usage meter and status strip ([95ce0e2](https://github.com/barnolacesc/dockyard/commit/95ce0e2c94515c9fe38ce18dfda688f56fd45faa))
* **sidebar:** add collapsible icon-rail mode ([a84b3ef](https://github.com/barnolacesc/dockyard/commit/a84b3efb68144999777303cdf3337e447318db7e))
* **sidebar:** add collapsible rail mode ([0e0f318](https://github.com/barnolacesc/dockyard/commit/0e0f3183c5aba63145237e66d65d025f71b8fdbe))
* **sidebar:** add global Open PRs and Recent sections ([b82d258](https://github.com/barnolacesc/dockyard/commit/b82d25806e9195bbb31ddf068b2471eb8a775ac9))
* **sidebar:** add manual drag-to-reorder for projects and workstreams ([be5df25](https://github.com/barnolacesc/dockyard/commit/be5df25b2ab83c66f1d5875fe38a0c96abde1c4c))
* **sidebar:** add manual refresh button for updates ([dd41245](https://github.com/barnolacesc/dockyard/commit/dd41245e651ada67aa184868aeccd1fe3496fd49))
* **sidebar:** add manual refresh button for updates ([af5ff8e](https://github.com/barnolacesc/dockyard/commit/af5ff8e89ac271defd44af1dffd2103d4c2b9540))
* **sidebar:** add manual reorder ([25ce166](https://github.com/barnolacesc/dockyard/commit/25ce166fd663524a01b049c6692f48362f634f81))
* **sidebar:** add self-updater button to rebuild app locally ([0430e14](https://github.com/barnolacesc/dockyard/commit/0430e14163b2bdda0eea5e52d3f42f575f94fc93))
* **sidebar:** add summary stats footer ([2e30509](https://github.com/barnolacesc/dockyard/commit/2e305099a5a8d599940ac23eed113987458054ea))
* **sidebar:** bigger Current/Weekly usage meter, pin Recent to bottom ([f4d1a18](https://github.com/barnolacesc/dockyard/commit/f4d1a1896b0e87137994bb112719d9a921bf54b8))
* **sidebar:** click usage meter to refresh on demand ([fc94a73](https://github.com/barnolacesc/dockyard/commit/fc94a73518933d0722a5c67f14dff197ad70e56b))
* **sidebar:** declutter sort control, add uncommitted-changes hint ([0396e87](https://github.com/barnolacesc/dockyard/commit/0396e87a512368bf345da1af7fd47006e33ec25f))
* **sidebar:** highlight workstreams when agent needs attention ([a303d9b](https://github.com/barnolacesc/dockyard/commit/a303d9b3fb7f982aa0130d223b685017f440eb8a))
* **sidebar:** show real Claude usage via 'claude -p /usage' ([785b0b9](https://github.com/barnolacesc/dockyard/commit/785b0b983b514228b0db61f50b9c97c703706b34))
* **sidebar:** update ActivityIndicator signature and inject AgentStateStore ([5e8f001](https://github.com/barnolacesc/dockyard/commit/5e8f00190f7c73e41364ce0d159c053517ca4155))
* skip teardown scripts the user never approved ([0d3c892](https://github.com/barnolacesc/dockyard/commit/0d3c89228df6a6756607e59cb503a5ff30095db3))
* **splits:** toggle split orientation between horizontal and vertical ([91e56c0](https://github.com/barnolacesc/dockyard/commit/91e56c0a5d583bda96ae4209b0fc5fd9e38884df))
* support conductor.json and superset config as script fallbacks ([#261](https://github.com/barnolacesc/dockyard/issues/261)) ([0a4f0bc](https://github.com/barnolacesc/dockyard/commit/0a4f0bc32c522b6053d843df1c3c0cc7f5076894)), closes [#256](https://github.com/barnolacesc/dockyard/issues/256)
* support drag-and-drop of files and text onto embedded terminal ([#312](https://github.com/barnolacesc/dockyard/issues/312)) ([1d568a6](https://github.com/barnolacesc/dockyard/commit/1d568a6602e9368a34396e780a4054e57e5957ab))
* sync terminal color scheme with system dark/light mode ([#362](https://github.com/barnolacesc/dockyard/issues/362)) ([a6dd299](https://github.com/barnolacesc/dockyard/commit/a6dd299c2fc3280d95847df51846fbd8447bae57)), closes [#359](https://github.com/barnolacesc/dockyard/issues/359)
* System notifications and application rename ([f60f61a](https://github.com/barnolacesc/dockyard/commit/f60f61abffad7c312265bd1069216d7a17cdbbdd))
* **telemetry:** enrich Umami payloads and broaden tracked events ([#450](https://github.com/barnolacesc/dockyard/issues/450)) ([7648189](https://github.com/barnolacesc/dockyard/commit/7648189bd5caa57fa884d9d499d79ce448b89e43))
* **terminal:** add system notifications for agent attention ([238bd24](https://github.com/barnolacesc/dockyard/commit/238bd24c1e9e02dd6803af6ef0ccdcdcade5787c))
* **ui:** Cmd+N opens directory picker directly ([938a1dd](https://github.com/barnolacesc/dockyard/commit/938a1dd251e5e14fc739de5d1e800227493123fe))
* **ui:** design-system foundation and polish across all surfaces ([b0c18ad](https://github.com/barnolacesc/dockyard/commit/b0c18ad0dfa4ef4c02fc68dd9f14fc1c76349f69))
* **ui:** update sidebar and overview call sites for agent state indicator ([0ff6662](https://github.com/barnolacesc/dockyard/commit/0ff6662eeec58cd43ae71d04d3293de91378cc39))
* update main branch and clean up after purging a workstream ([#369](https://github.com/barnolacesc/dockyard/issues/369)) ([f20b13c](https://github.com/barnolacesc/dockyard/commit/f20b13c14f5aed4776cb6315c51bcccd9ea21aeb))
* **updater:** auto-prompt for updates and self-relaunch after install ([24bfa7e](https://github.com/barnolacesc/dockyard/commit/24bfa7eebf3be8130b488fda0a07cee40ca03be6))
* **updater:** install in background to avoid killing active sessions ([f8bdab8](https://github.com/barnolacesc/dockyard/commit/f8bdab8e7826b2c2e521d9904337353780420e8b))
* use git hash for local release versions and disable update banner ([eebed94](https://github.com/barnolacesc/dockyard/commit/eebed943c3094732c5d24689044bbc72bc9db1b8))
* **website:** add docs section, issue templates, and improve site navigation ([#342](https://github.com/barnolacesc/dockyard/issues/342)) ([a20d0f0](https://github.com/barnolacesc/dockyard/commit/a20d0f0ce7f38c995cdfed8374e0cba456bd536f)), closes [#338](https://github.com/barnolacesc/dockyard/issues/338)
* **website:** add download button to /get/ page ([#240](https://github.com/barnolacesc/dockyard/issues/240)) ([3f1b212](https://github.com/barnolacesc/dockyard/commit/3f1b212fdbdd18aee032053a16642271fe793fb8)), closes [#231](https://github.com/barnolacesc/dockyard/issues/231)
* **website:** add llms.txt for AI crawler discovery ([#156](https://github.com/barnolacesc/dockyard/issues/156)) ([1e4fcc2](https://github.com/barnolacesc/dockyard/commit/1e4fcc2d7fb9c3c2f13eaefd113ce0460c7d000e))
* **website:** embed YouTube demo video in hero section ([#185](https://github.com/barnolacesc/dockyard/issues/185)) ([fb94c51](https://github.com/barnolacesc/dockyard/commit/fb94c511f49dd09fdf1b7e3c25a80b347c1bfada))
* wire codex usage meter into sidebar with provider switching ([6d9bb8e](https://github.com/barnolacesc/dockyard/commit/6d9bb8ed2b0e1ad0a5e1083236b1f22a3ef8b3f9))
* **workspace:** add manual rename option for workstreams via context menu ([1f054f4](https://github.com/barnolacesc/dockyard/commit/1f054f40f94dab6690e43f8b6a8914266a2fdde0))
* **workspace:** add manual rename option for workstreams via context menu ([9dc24d1](https://github.com/barnolacesc/dockyard/commit/9dc24d152ce00ea580c425f0977ea42539837974))
* **workspace:** add unread tab notifications and remove legacy references ([fd54773](https://github.com/barnolacesc/dockyard/commit/fd547739ec0f3f13f194208fdebb7c02db6df98d))
* **workspace:** add unread tab notifications and remove legacy references ([fd54773](https://github.com/barnolacesc/dockyard/commit/fd547739ec0f3f13f194208fdebb7c02db6df98d))
* **workspace:** add unread tab notifications and remove legacy references ([da32225](https://github.com/barnolacesc/dockyard/commit/da3222548da9830336ed749f2e9f7e2c19bea129))
* **workstream:** fix environment and tmux mode in agent command ([957a7ad](https://github.com/barnolacesc/dockyard/commit/957a7ad534b1e3da9661ab637dbebe68f22852d2))
* **workstream:** generate claude settings and pass --settings on launch ([fbd1f72](https://github.com/barnolacesc/dockyard/commit/fbd1f72732668b211aac84de2d0dfa13a84d0ea0))
* **workstream:** sync branch renames instantly via HEAD watcher ([22fae30](https://github.com/barnolacesc/dockyard/commit/22fae3071072f0f8398d5909a37c67d4f1aa7094))


### Bug Fixes

* activate venv in run script by prepending source venv/bin/activate ([c821632](https://github.com/barnolacesc/dockyard/commit/c821632e03817827af24490d9ec4ae04a1338ce2))
* add privacy entitlements and TCC usage descriptions for embedded terminal ([#171](https://github.com/barnolacesc/dockyard/issues/171)) ([87c4216](https://github.com/barnolacesc/dockyard/commit/87c4216482fe07fe5c4797ab6ddf4829b8c0995f)), closes [#167](https://github.com/barnolacesc/dockyard/issues/167)
* align CFBundleVersion with semver so Sparkle detects updates ([#129](https://github.com/barnolacesc/dockyard/issues/129)) ([0bcb0aa](https://github.com/barnolacesc/dockyard/commit/0bcb0aa42c968725bb0efdc76b6f8c0b5b3bf9fd))
* align local release script signing with CI workflow ([#282](https://github.com/barnolacesc/dockyard/issues/282)) ([76a0dcf](https://github.com/barnolacesc/dockyard/commit/76a0dcfb7ceaba7d2db25614a1da33d39f3a13d2))
* **app:** resolve sluggish termination and spotlight indexing, hide update banner ([9faa6fe](https://github.com/barnolacesc/dockyard/commit/9faa6fe3fe11e2bd7fe78e2b92407f20c336c939))
* auto-focus terminal when selecting workstream from sidebar ([#402](https://github.com/barnolacesc/dockyard/issues/402)) ([b87395c](https://github.com/barnolacesc/dockyard/commit/b87395c6cff7f4f33db05a7d6f31d4d092896df3)), closes [#394](https://github.com/barnolacesc/dockyard/issues/394)
* avoid main-actor notification callback crash ([#289](https://github.com/barnolacesc/dockyard/issues/289)) ([ec03f7d](https://github.com/barnolacesc/dockyard/commit/ec03f7d7cd2b1fcce5713de683b84b0060eb2d79))
* break up complex ProjectSidebar body to fix release build failure ([#175](https://github.com/barnolacesc/dockyard/issues/175)) ([c49002a](https://github.com/barnolacesc/dockyard/commit/c49002a15646bebb7306db175a5fd0cdf25989c5))
* **browser:** enable passkey support in embedded browser ([#366](https://github.com/barnolacesc/dockyard/issues/366)) ([e940ffa](https://github.com/barnolacesc/dockyard/commit/e940ffac87aa5df41142e19edf05873312a7516c))
* **browser:** handle JavaScript alert, confirm, and prompt dialogs ([#184](https://github.com/barnolacesc/dockyard/issues/184)) ([e4e40bf](https://github.com/barnolacesc/dockyard/commit/e4e40bfaad9ab6347de3dac5050e7b188158ec68))
* **browser:** implement runOpenPanelWith for embedded WKWebView ([2575f64](https://github.com/barnolacesc/dockyard/commit/2575f64141dfdba737d5d48d565c6ced3b2b652d))
* **build:** generate AppCommit.swift before xcodegen ([8c0e911](https://github.com/barnolacesc/dockyard/commit/8c0e9115f827c3f7c84565fa2dec54444c7ddb26))
* **build:** generate AppCommit.swift before xcodegen (fixes fresh-clone build) ([697878c](https://github.com/barnolacesc/dockyard/commit/697878c347ac9edc6bc88a0415f4b5cdf5e249f6))
* bundle ghostty terminfo and shell integration in app resources ([#283](https://github.com/barnolacesc/dockyard/issues/283)) ([bd4ea71](https://github.com/barnolacesc/dockyard/commit/bd4ea712cec51ae8d750dfc12afb10500e722eec))
* cache isGitRepo and port state to avoid main-thread I/O in sidebar ([#299](https://github.com/barnolacesc/dockyard/issues/299)) ([1a9999f](https://github.com/barnolacesc/dockyard/commit/1a9999f109d4f1a43480424ea85f95aeb972dc84))
* cache WKWebView instances to prevent browser tab reload on switch ([#183](https://github.com/barnolacesc/dockyard/issues/183)) ([b6bd587](https://github.com/barnolacesc/dockyard/commit/b6bd587cdb252eb849209af8e9e844449548137a))
* check Ghostty resources exist before building ([#297](https://github.com/barnolacesc/dockyard/issues/297)) ([c89ca5a](https://github.com/barnolacesc/dockyard/commit/c89ca5a2c1b22b472427a605eadc2d1683bb982c)), closes [#284](https://github.com/barnolacesc/dockyard/issues/284)
* **ci:** add --options=runtime to framework re-signing step ([#108](https://github.com/barnolacesc/dockyard/issues/108)) ([5dcb866](https://github.com/barnolacesc/dockyard/commit/5dcb8668426582d6d0c6bc19d085daafc3666dd5))
* **ci:** build Monaco editor before xcodegen in release workflow ([#415](https://github.com/barnolacesc/dockyard/issues/415)) ([ff7907f](https://github.com/barnolacesc/dockyard/commit/ff7907fa39f33af6c8c4a289033fae4d91e4f42e))
* **ci:** cache ghostty share dirs needed by xcodegen ([#285](https://github.com/barnolacesc/dockyard/issues/285)) ([7b243c3](https://github.com/barnolacesc/dockyard/commit/7b243c30e3f2d1dd5e1111099f2388e9e8b9177d))
* **ci:** download appcast from previous release, not latest ([#423](https://github.com/barnolacesc/dockyard/issues/423)) ([062b328](https://github.com/barnolacesc/dockyard/commit/062b328ed43e0db770fdb8f3b67e0fe644c9f405))
* **ci:** increase Node heap size for Monaco editor build ([#416](https://github.com/barnolacesc/dockyard/issues/416)) ([ed37bdb](https://github.com/barnolacesc/dockyard/commit/ed37bdbf2ee8df457a7a4d967b10a7ed33e24ef9))
* **ci:** make dSYM upload non-blocking for releases ([#133](https://github.com/barnolacesc/dockyard/issues/133)) ([e73b829](https://github.com/barnolacesc/dockyard/commit/e73b8299924c5b0a05b6ee0672d7cc2bd1a17a9e))
* **ci:** prevent premature website deploy during releases ([#145](https://github.com/barnolacesc/dockyard/issues/145)) ([dd2967c](https://github.com/barnolacesc/dockyard/commit/dd2967c4a3b87a0eb225eaf1ae4797c95761e732))
* clean up outdated keyboard shortcuts from Help view and fix Menu shortcut conflicts ([6ea617a](https://github.com/barnolacesc/dockyard/commit/6ea617a9acfb72833a4feaef7c9d80d35583425b))
* close button on workspace tabs not intercepting clicks ([#208](https://github.com/barnolacesc/dockyard/issues/208)) ([e51bd82](https://github.com/barnolacesc/dockyard/commit/e51bd8233334eb07b0a37fb06dbd1f751683f424))
* close button on workspace tabs not working ([#203](https://github.com/barnolacesc/dockyard/issues/203)) ([571dab4](https://github.com/barnolacesc/dockyard/commit/571dab4ded1d133ef66d262d1537c6e44636a744))
* Cmd+Shift+N opens existing project directory picker ([329cef1](https://github.com/barnolacesc/dockyard/commit/329cef1680ea25deca29649c3764d9e2eefde242))
* Cmd+Shift+N opens existing project directory picker ([b9c5098](https://github.com/barnolacesc/dockyard/commit/b9c5098438bd8ef1436c52b26c0971b0cb34cd03))
* consolidate settings from 7 sections to 4 ([#242](https://github.com/barnolacesc/dockyard/issues/242)) ([9607073](https://github.com/barnolacesc/dockyard/commit/9607073d1155333d6c2270ac61b78b005728f361)), closes [#233](https://github.com/barnolacesc/dockyard/issues/233)
* correct TmuxSessionTests assertions to match actual output ([#138](https://github.com/barnolacesc/dockyard/issues/138)) ([76dbb87](https://github.com/barnolacesc/dockyard/commit/76dbb87cae1e2dbb6360dbebf35cf810324a8dae)), closes [#137](https://github.com/barnolacesc/dockyard/issues/137)
* create empty initial commit on git init to enable worktrees ([#252](https://github.com/barnolacesc/dockyard/issues/252)) ([656e5f3](https://github.com/barnolacesc/dockyard/commit/656e5f38a80530fa037b898b6a4a2cc4c0703961))
* create logs directory before revealing in Finder ([#201](https://github.com/barnolacesc/dockyard/issues/201)) ([86b8344](https://github.com/barnolacesc/dockyard/commit/86b83444ad8cfa52e93f23d6233feaca0b3208fc))
* deduplicate versions and filter noise in Sparkle changelog ([#425](https://github.com/barnolacesc/dockyard/issues/425)) ([30c48d9](https://github.com/barnolacesc/dockyard/commit/30c48d985ac3005582e8257862e8df4e2114089d))
* **deps:** update dependency @codingame/monaco-vscode-all-language-default-extensions to v30.0.1 ([#408](https://github.com/barnolacesc/dockyard/issues/408)) ([5b7a85f](https://github.com/barnolacesc/dockyard/commit/5b7a85f79ce63fae62186ac968d98adae574c4e6))
* **deps:** update dependency @codingame/monaco-vscode-api to v30.0.1 ([#409](https://github.com/barnolacesc/dockyard/issues/409)) ([a8e7f45](https://github.com/barnolacesc/dockyard/commit/a8e7f45786c779dab7dc0b2479deaf2898b06e33))
* **deps:** update dependency @codingame/monaco-vscode-languages-service-override to v30.0.1 ([#412](https://github.com/barnolacesc/dockyard/issues/412)) ([55acef4](https://github.com/barnolacesc/dockyard/commit/55acef4169279f00c1e07ecc04e279cdb655fac7))
* **deps:** update dependency @codingame/monaco-vscode-standalone-css-language-features to v30.0.1 ([#413](https://github.com/barnolacesc/dockyard/issues/413)) ([522052a](https://github.com/barnolacesc/dockyard/commit/522052a7565ada24dcf416d21fb9e4cab0065516))
* **deps:** update dependency @codingame/monaco-vscode-standalone-html-language-features to v30.0.1 ([#420](https://github.com/barnolacesc/dockyard/issues/420)) ([20517fd](https://github.com/barnolacesc/dockyard/commit/20517fd05a4054ceca73154cf61b527a1d260a31))
* **deps:** update dependency @codingame/monaco-vscode-standalone-json-language-features to v30.0.1 ([#421](https://github.com/barnolacesc/dockyard/issues/421)) ([821c6b6](https://github.com/barnolacesc/dockyard/commit/821c6b6c28e64f1a044a15d76a3c5a662dd7a65f))
* **deps:** update dependency @codingame/monaco-vscode-standalone-typescript-language-features to v30.0.1 ([#427](https://github.com/barnolacesc/dockyard/issues/427)) ([0f8f342](https://github.com/barnolacesc/dockyard/commit/0f8f3425148fcbebc43f60fbc66a630d807425c6))
* **deps:** update dependency @codingame/monaco-vscode-textmate-service-override to v30.0.1 ([#428](https://github.com/barnolacesc/dockyard/issues/428)) ([bdaf790](https://github.com/barnolacesc/dockyard/commit/bdaf79023b939604603c78b6a21b0ee51332b225))
* **deps:** update dependency @codingame/monaco-vscode-theme-defaults-default-extension to v30.0.1 ([#431](https://github.com/barnolacesc/dockyard/issues/431)) ([13ce269](https://github.com/barnolacesc/dockyard/commit/13ce269d433784c2a70c65d886258750863f6243))
* **deps:** update dependency @codingame/monaco-vscode-theme-service-override to v30.0.1 ([#432](https://github.com/barnolacesc/dockyard/issues/432)) ([cbb8137](https://github.com/barnolacesc/dockyard/commit/cbb8137e5831b987d034287f7f3d4f678204d30f))
* **deps:** update dependency monaco-editor to v30.0.1 ([#434](https://github.com/barnolacesc/dockyard/issues/434)) ([972fa25](https://github.com/barnolacesc/dockyard/commit/972fa25353350dd9e484b555c50dd64894dd9587))
* **deps:** update monaco-vscode to v31 ([#459](https://github.com/barnolacesc/dockyard/issues/459)) ([f1b1347](https://github.com/barnolacesc/dockyard/commit/f1b1347afb2b7a6694181279cad1e1200c1c2875))
* detect CLI tools in fish shell and Nix environments ([#300](https://github.com/barnolacesc/dockyard/issues/300)) ([2c2c5b1](https://github.com/barnolacesc/dockyard/commit/2c2c5b1e624fc284e9d86443b7066c8134e87ba1))
* differentiate merged vs open PRs and make PR badges clickable in worktree list ([#321](https://github.com/barnolacesc/dockyard/issues/321)) ([58d9c73](https://github.com/barnolacesc/dockyard/commit/58d9c7385156090d7a329c2c973b076e81735b97))
* disable update checker in debug builds ([#209](https://github.com/barnolacesc/dockyard/issues/209)) ([ddb0e54](https://github.com/barnolacesc/dockyard/commit/ddb0e54414eaf84e82af172e5758025843af75a4))
* discover CLI tools from user's login shell PATH ([#196](https://github.com/barnolacesc/dockyard/issues/196)) ([b00ae30](https://github.com/barnolacesc/dockyard/commit/b00ae30edefa0939a67767ec039537ebc3fc4ce1))
* dispatch notification authorization handler to main thread ([#275](https://github.com/barnolacesc/dockyard/issues/275)) ([fee40fc](https://github.com/barnolacesc/dockyard/commit/fee40fc4a99acc49d0243ed7d863927af6872202)), closes [#274](https://github.com/barnolacesc/dockyard/issues/274)
* DMG skyline clipped by Finder status bar ([#424](https://github.com/barnolacesc/dockyard/issues/424)) ([c087cb9](https://github.com/barnolacesc/dockyard/commit/c087cb9ede4313aaa3f0f6fcb21739cf73ffc2b3))
* don't double-escape tmux command argument ([#115](https://github.com/barnolacesc/dockyard/issues/115)) ([91aad5e](https://github.com/barnolacesc/dockyard/commit/91aad5eca06148d9739f41438fd5ea19e0ab77a5))
* enable desktop notifications by adding UNUserNotificationCenterDelegate ([#269](https://github.com/barnolacesc/dockyard/issues/269)) ([0c5d9f1](https://github.com/barnolacesc/dockyard/commit/0c5d9f14edd352a9f84af8cafa476d2f2fca637f))
* enable extended-keys in tmux config for Shift+Enter support ([#441](https://github.com/barnolacesc/dockyard/issues/441)) ([4e54e75](https://github.com/barnolacesc/dockyard/commit/4e54e75d46b9223f599fb8cded1d2e873695712f))
* fade onboarding content so skyline remains visible in small windows ([#245](https://github.com/barnolacesc/dockyard/issues/245)) ([c0b998c](https://github.com/barnolacesc/dockyard/commit/c0b998c81827e0321f1cff9dc3e5e8e2ee03eb45))
* Fish 4.0 shell escaping breaks tmux and agent launch ([#324](https://github.com/barnolacesc/dockyard/issues/324)) ([323d136](https://github.com/barnolacesc/dockyard/commit/323d136350d1bd803f446d78031403765acb7b69))
* flatten tmux command to single sh -c level, eliminate nested escaping ([#114](https://github.com/barnolacesc/dockyard/issues/114)) ([c42631f](https://github.com/barnolacesc/dockyard/commit/c42631f113abf10e71498088391b011705b1cbb6))
* github url links to remote origin instead of upstream base repo and includes branch path ([09f7aa5](https://github.com/barnolacesc/dockyard/commit/09f7aa56ab71cd0ef57b0f3756f8fadf5f5db603))
* group Monaco VSCode packages in Renovate config ([#439](https://github.com/barnolacesc/dockyard/issues/439)) ([02e9569](https://github.com/barnolacesc/dockyard/commit/02e9569ad980d3c61070dd9b25da826353746b36)), closes [#436](https://github.com/barnolacesc/dockyard/issues/436)
* handle Claude Code versions without --name flag ([#191](https://github.com/barnolacesc/dockyard/issues/191)) ([18d805b](https://github.com/barnolacesc/dockyard/commit/18d805ba3c6b6aaec023b35ac91eb3ae01823f48))
* handle notification authorization on main thread ([#287](https://github.com/barnolacesc/dockyard/issues/287)) ([6376d3a](https://github.com/barnolacesc/dockyard/commit/6376d3a78e9a630f0bdf4a4d97811d9c18d0f9aa))
* handle notification delivery callback off main thread ([#293](https://github.com/barnolacesc/dockyard/issues/293)) ([d31f06f](https://github.com/barnolacesc/dockyard/commit/d31f06fcb42113e420fabb820d7104d237026157))
* hide add-workstream button for non-git projects ([#204](https://github.com/barnolacesc/dockyard/issues/204)) ([af30344](https://github.com/barnolacesc/dockyard/commit/af30344d62018e5015936a92576a799d6f67134d))
* **hooks:** shell-quote helper path in claude-settings.json ([53ee750](https://github.com/barnolacesc/dockyard/commit/53ee750dfb3c9b1809c601f4fc8fece0bcbcd726))
* host appcast on website to avoid Sparkle update race condition ([#149](https://github.com/barnolacesc/dockyard/issues/149)) ([5984c50](https://github.com/barnolacesc/dockyard/commit/5984c5012a7632df4d59e55bad03309cd5070d5a))
* increase DMG window height so skyline is visible ([#238](https://github.com/barnolacesc/dockyard/issues/238)) ([79e9a32](https://github.com/barnolacesc/dockyard/commit/79e9a32919973d639418d06a71929a0e83f2c360)), closes [#230](https://github.com/barnolacesc/dockyard/issues/230)
* init ghostty submodule properly instead of symlinking entire directory ([#323](https://github.com/barnolacesc/dockyard/issues/323)) ([702f786](https://github.com/barnolacesc/dockyard/commit/702f7867a634311eeff068e8674480add57da143)), closes [#322](https://github.com/barnolacesc/dockyard/issues/322)
* inject login shell PATH into terminal environment ([#205](https://github.com/barnolacesc/dockyard/issues/205)) ([2aa33aa](https://github.com/barnolacesc/dockyard/commit/2aa33aa111cfafaa42938f8da6009d9971b968ac))
* keep usage meter switcher visible when provider has no data ([440c30f](https://github.com/barnolacesc/dockyard/commit/440c30fdae5eb2fe8d4b3094e7fe391d9af03775))
* keep usage meter switcher visible when provider has no data ([281bf70](https://github.com/barnolacesc/dockyard/commit/281bf705bb6c862293ea8421791d9b5e08324e2e))
* keep workstream views alive across rapid Cmd+[/] switching ([#372](https://github.com/barnolacesc/dockyard/issues/372)) ([48642ab](https://github.com/barnolacesc/dockyard/commit/48642ab80d7cbd348d59e12025e507bb4d1e8120))
* match ghostty trackpad scroll speed and momentum ([#263](https://github.com/barnolacesc/dockyard/issues/263)) ([60996a2](https://github.com/barnolacesc/dockyard/commit/60996a2e26a8fae0df891e51babbfe527a2bba81)), closes [#262](https://github.com/barnolacesc/dockyard/issues/262)
* match WKUIDelegate completion handler signatures for concurrency ([#212](https://github.com/barnolacesc/dockyard/issues/212)) ([9d807a5](https://github.com/barnolacesc/dockyard/commit/9d807a5213049db058ca715c3d0b2c961a4d1944))
* move notification authorization to applicationDidFinishLaunching ([#277](https://github.com/barnolacesc/dockyard/issues/277)) ([6085ffd](https://github.com/barnolacesc/dockyard/commit/6085ffd0e0ed57d2ec82f579964c4499281285af)), closes [#274](https://github.com/barnolacesc/dockyard/issues/274)
* persist quick action runner across workstream navigation ([#317](https://github.com/barnolacesc/dockyard/issues/317)) ([3c04488](https://github.com/barnolacesc/dockyard/commit/3c0448804f373d5d91d8339be1347b3453cd8940))
* persist split pane state across workstream switches ([c746dbf](https://github.com/barnolacesc/dockyard/commit/c746dbfdc2dabcb23c79c049d743849b6d39503a))
* PR number formatting and worktree zig-out symlink ([#301](https://github.com/barnolacesc/dockyard/issues/301)) ([d9b3a9b](https://github.com/barnolacesc/dockyard/commit/d9b3a9b68fd072a9d545fa254cdccee9111eab12))
* prefer login shell PATH for tool detection ([#250](https://github.com/barnolacesc/dockyard/issues/250)) ([407683d](https://github.com/barnolacesc/dockyard/commit/407683dccfcb27f3b00f30a989dc0b216a54b331))
* preserve active tab when cycling workstreams with Cmd+Shift+[/] ([#318](https://github.com/barnolacesc/dockyard/issues/318)) ([e4547be](https://github.com/barnolacesc/dockyard/commit/e4547be28a8d708996f2437450518b07588c075c))
* preserve left pane view identity when collapsing split pane ([d826072](https://github.com/barnolacesc/dockyard/commit/d8260722d5a037a5d00bfcf392b588ad9a729ead))
* preserve run terminal visibility across workstream switching ([#375](https://github.com/barnolacesc/dockyard/issues/375)) ([2a9d37b](https://github.com/barnolacesc/dockyard/commit/2a9d37b05458076bea9e9449d28d2b58832ee8f0))
* preserve terminal and browser tabs across workspace navigation ([#168](https://github.com/barnolacesc/dockyard/issues/168)) ([be89532](https://github.com/barnolacesc/dockyard/commit/be89532f3fec4c23715bca40715306c665d5543d))
* preserve workspace tab on switch and across restarts ([fcb3321](https://github.com/barnolacesc/dockyard/commit/fcb33219571e8e7ac34bfc3e61731495f2b573b7))
* preserve workspace tabs across switches ([510ad0f](https://github.com/barnolacesc/dockyard/commit/510ad0f2f8302e6e069997328faaab4eaf76e8cb))
* prevent user tmux config from leaking into sessions ([#272](https://github.com/barnolacesc/dockyard/issues/272)) ([c7ccef9](https://github.com/barnolacesc/dockyard/commit/c7ccef93ed8236a6bcbb8ee277c6c1ffe4fa24b7))
* propagate window resize to Ghostty ([#443](https://github.com/barnolacesc/dockyard/issues/443)) ([93f4da1](https://github.com/barnolacesc/dockyard/commit/93f4da143fa6a3937e95509484b58a059111afb7))
* re-sort sidebar projects when workstream activity updates lastAccessedAt ([#327](https://github.com/barnolacesc/dockyard/issues/327)) ([0005ed6](https://github.com/barnolacesc/dockyard/commit/0005ed624fc45ad87843a4960e6e59dadfe37c10))
* read Sparkle changelog from CHANGELOG.md instead of GitHub release ([#221](https://github.com/barnolacesc/dockyard/issues/221)) ([087afee](https://github.com/barnolacesc/dockyard/commit/087afee420dd88c7028870e5a571c8a19066b511))
* recover from invalid login shell paths ([85bc536](https://github.com/barnolacesc/dockyard/commit/85bc53642d2ef3c32408e4b1957af9b447cdd4a7))
* refresh git repo cache immediately when project is added via drag-drop ([#325](https://github.com/barnolacesc/dockyard/issues/325)) ([6921180](https://github.com/barnolacesc/dockyard/commit/692118070cf0254143ab297151aca7afb2489399))
* refresh project overview worktrees on project switch ([91675e8](https://github.com/barnolacesc/dockyard/commit/91675e8a2b4048878fb41976b10d7847da8defa7))
* refresh project overview worktrees on project switch ([5478290](https://github.com/barnolacesc/dockyard/commit/5478290e3ec0a4be569dbcc0cfc6558c3bd94ac5))
* remove sendable requirement from notification request protocol ([#291](https://github.com/barnolacesc/dockyard/issues/291)) ([337ff89](https://github.com/barnolacesc/dockyard/commit/337ff893ede250ac3f8ccaa65d863696eaf0b14f))
* remove stale baseDirectory argument from MarkdownContentView call ([#106](https://github.com/barnolacesc/dockyard/issues/106)) ([1758aba](https://github.com/barnolacesc/dockyard/commit/1758aba868bd81b884a445f59162f641b0db3e2e))
* remove web-browser entitlement that requires Apple approval ([#378](https://github.com/barnolacesc/dockyard/issues/378)) ([31c0578](https://github.com/barnolacesc/dockyard/commit/31c0578f862b7e49dda044be1f8b7c9a3c2d4456))
* rename Abandon PR to Close PR to match GitHub terminology ([#403](https://github.com/barnolacesc/dockyard/issues/403)) ([061a6c3](https://github.com/barnolacesc/dockyard/commit/061a6c3e7bff1fb708e5c8c04faee8b6727275f3)), closes [#397](https://github.com/barnolacesc/dockyard/issues/397)
* repair codingCLI refactor fallout and stale shell-quote test ([ebfa8cb](https://github.com/barnolacesc/dockyard/commit/ebfa8cb61e2ddbf5226d7456372046f8336263d7))
* replace blocking runModal calls with async alternatives ([#148](https://github.com/barnolacesc/dockyard/issues/148)) ([a0d7e73](https://github.com/barnolacesc/dockyard/commit/a0d7e734bcf22de1f4a1d81ffc71b16d0457639d))
* resolve build error and warnings in ContentView and TerminalApp ([#265](https://github.com/barnolacesc/dockyard/issues/265)) ([06d476d](https://github.com/barnolacesc/dockyard/commit/06d476d7fb54bd2d4d9b643fb13ad378824f93f2))
* resolve compiler warnings in Launcher, BrowserView, and Updater ([#241](https://github.com/barnolacesc/dockyard/issues/241)) ([645ea15](https://github.com/barnolacesc/dockyard/commit/645ea15efdfd3e7a6424eff7a958fa2e5ebb04af)), closes [#228](https://github.com/barnolacesc/dockyard/issues/228)
* resolve LSP false positives for conditionally compiled AppConstants ([#213](https://github.com/barnolacesc/dockyard/issues/213)) ([a105cf6](https://github.com/barnolacesc/dockyard/commit/a105cf6964f123743a9b0abf6b2bf5e463c86763)), closes [#211](https://github.com/barnolacesc/dockyard/issues/211)
* resolve merge conflicts and syntax errors after rename ([9bb9d53](https://github.com/barnolacesc/dockyard/commit/9bb9d537f2d1c86d349920d0cd9e82e35efad000))
* resolve opencode agent terminal rendering and replace update banner with version hash ([f78f7dc](https://github.com/barnolacesc/dockyard/commit/f78f7dc78ef24f8eae241739ca9841f9e7b710e9))
* respawn agent in tmux mode when process exits ([#267](https://github.com/barnolacesc/dockyard/issues/267)) ([f8e54a1](https://github.com/barnolacesc/dockyard/commit/f8e54a1c32152c064748540ed95550201824706f))
* retry GitHub release asset uploads ([#295](https://github.com/barnolacesc/dockyard/issues/295)) ([f37aa7f](https://github.com/barnolacesc/dockyard/commit/f37aa7fbeab771937a8999ae191389a3041ac48d))
* revert worktree-create hook to symlink only xcframework ([#273](https://github.com/barnolacesc/dockyard/issues/273)) ([9ed32b5](https://github.com/barnolacesc/dockyard/commit/9ed32b5584ba69ce097bb7c8f10123b8a9568151))
* revert ZStack-all-workstreams to single active TerminalContainerView ([#374](https://github.com/barnolacesc/dockyard/issues/374)) ([e68cb0e](https://github.com/barnolacesc/dockyard/commit/e68cb0e2c08845fcb521809e14dabd45a049047f))
* rewrite ff-run to exec command directly for ghostty PTY compatibility ([#166](https://github.com/barnolacesc/dockyard/issues/166)) ([90871a9](https://github.com/barnolacesc/dockyard/commit/90871a9f87772ba24ad5400cd8a40e2e74cc9981))
* run build in worktree-create hook for SourceKit resolution ([#163](https://github.com/barnolacesc/dockyard/issues/163)) ([1184e7b](https://github.com/barnolacesc/dockyard/commit/1184e7bd3070ec75df62db098ee4fdc436e7092d)), closes [#161](https://github.com/barnolacesc/dockyard/issues/161)
* run setup/run/teardown scripts in user's login shell ([#135](https://github.com/barnolacesc/dockyard/issues/135)) ([b9d8340](https://github.com/barnolacesc/dockyard/commit/b9d8340a968ccd53859615d7087f869695dc3b2f))
* run worktree build in background to speed up creation ([#214](https://github.com/barnolacesc/dockyard/issues/214)) ([a2ed834](https://github.com/barnolacesc/dockyard/commit/a2ed83426974ec7a962e59a0e29d6e1c9c0adf5b))
* scope tmux respawn hook to agent sessions only ([#268](https://github.com/barnolacesc/dockyard/issues/268)) ([e4b57af](https://github.com/barnolacesc/dockyard/commit/e4b57af886f826acc73b30c1dd4c857ff2d7aaf4))
* separate debug entitlements to fix ad-hoc signed builds ([#368](https://github.com/barnolacesc/dockyard/issues/368)) ([c155ca4](https://github.com/barnolacesc/dockyard/commit/c155ca4d5a101476452fa3c26b1fa7967782096b))
* set manual signing and remove redundant debug entitlements ([#381](https://github.com/barnolacesc/dockyard/issues/381)) ([2881455](https://github.com/barnolacesc/dockyard/commit/28814551982b8ce72d4e6fe6cb94aa4a8a06b0c8))
* set run-state files to 0600 and directories to 0700 ([#97](https://github.com/barnolacesc/dockyard/issues/97)) ([#121](https://github.com/barnolacesc/dockyard/issues/121)) ([8009d0d](https://github.com/barnolacesc/dockyard/commit/8009d0db9fe1a479c6a2246450514e37ac3b80c4))
* **shortcuts:** resolve keyboard navigation bugs ([2a0e4db](https://github.com/barnolacesc/dockyard/commit/2a0e4dbdd51d16f339e81e5898e21d910b04c2be))
* show correct shortcut numbers on closeable tabs ([#392](https://github.com/barnolacesc/dockyard/issues/392)) ([e9d4c3f](https://github.com/barnolacesc/dockyard/commit/e9d4c3fab3f6d8f55a904f952d75f5a437319459)), closes [#387](https://github.com/barnolacesc/dockyard/issues/387)
* show explicit desktop notifications even when app is active ([#266](https://github.com/barnolacesc/dockyard/issues/266)) ([f0b04ca](https://github.com/barnolacesc/dockyard/commit/f0b04caa4ab9bbda5c02b731ecf82184fb2ac301))
* show gh features when tool is installed regardless of auth state ([42dd387](https://github.com/barnolacesc/dockyard/commit/42dd387aa75175a9276b6eccb6215eaaa494a971))
* show spinner when environment pane is restarting ([#89](https://github.com/barnolacesc/dockyard/issues/89)) ([#120](https://github.com/barnolacesc/dockyard/issues/120)) ([7bc3fc3](https://github.com/barnolacesc/dockyard/commit/7bc3fc398e506e88b09062f59a5ba2a810d5cffa))
* sidebar archive button fails due to stale workstream index cache ([#170](https://github.com/barnolacesc/dockyard/issues/170)) ([3727c40](https://github.com/barnolacesc/dockyard/commit/3727c40af9e3db31ce27018abec071ab382337f7))
* sidebar branch name delay and improve workstream row content ([#306](https://github.com/barnolacesc/dockyard/issues/306)) ([86b83cf](https://github.com/barnolacesc/dockyard/commit/86b83cfa62b70a941db72b16d55fcca5a9756346))
* **sidebar:** render selected workstream frame in row ([9df4366](https://github.com/barnolacesc/dockyard/commit/9df436661bb1a96ac6568025ecfae0d5dcfce3c5))
* **sidebar:** separate workstream status signals ([1e5f0cf](https://github.com/barnolacesc/dockyard/commit/1e5f0cff6818eea8e9192e1e8bcab5b2a9f33f07))
* **sidebar:** separate workstream status signals ([2d4d9ab](https://github.com/barnolacesc/dockyard/commit/2d4d9ab7378fbf17a3889a893fc270dfcfb42a63))
* skip submodule dirty checks in git status ([#314](https://github.com/barnolacesc/dockyard/issues/314)) ([8ae6395](https://github.com/barnolacesc/dockyard/commit/8ae6395a24ad4a096a7fc2be8ba95e8f02af2203))
* skip symlinks when loading doc files in info panel ([#160](https://github.com/barnolacesc/dockyard/issues/160)) ([cd97a42](https://github.com/barnolacesc/dockyard/commit/cd97a42ec950d66da2bc04b5414d4b13d4286e23))
* split ProjectSidebar body into computed properties to fix type-check timeout ([#177](https://github.com/barnolacesc/dockyard/issues/177)) ([a48545c](https://github.com/barnolacesc/dockyard/commit/a48545cb22dc02eb6a585b4efb422d8585ca2f10))
* stop overriding PATH and redirecting stderr in agent launch ([#248](https://github.com/barnolacesc/dockyard/issues/248)) ([cbc1d19](https://github.com/barnolacesc/dockyard/commit/cbc1d194999e706abbbb324dea71330ae5ae46ab))
* suppress incomplete umbrella header warnings from GhosttyKit ([#199](https://github.com/barnolacesc/dockyard/issues/199)) ([9f4ad38](https://github.com/barnolacesc/dockyard/commit/9f4ad38c9e05b842898a8b8bb744c5d9af795336))
* sync IME preedit state with libghostty ([#458](https://github.com/barnolacesc/dockyard/issues/458)) ([a582cc2](https://github.com/barnolacesc/dockyard/commit/a582cc2048eb715576d86afb0a25c112c372d153))
* terminal mic/dictation + WKWebView mic + background setup ([5670bfb](https://github.com/barnolacesc/dockyard/commit/5670bfb0eb74cb9a4ae0748170d909e864366e6b))
* **terminal:** correct firstRect coords so system dictation can anchor ([1c438a2](https://github.com/barnolacesc/dockyard/commit/1c438a29647a27a523ebed856653e2acb5542009))
* **terminal:** update ghostty display ID when moving between screens ([bfcfb9f](https://github.com/barnolacesc/dockyard/commit/bfcfb9fde20b42444f4d8791f509a84e46375064))
* toolbar duplication and SourceKit-LSP false positives in worktrees ([#373](https://github.com/barnolacesc/dockyard/issues/373)) ([3bae95b](https://github.com/barnolacesc/dockyard/commit/3bae95b2b6ab81b06ec8fe4a28a44bd1980b2233))
* trigger Sparkle update from sidebar instead of opening website ([#237](https://github.com/barnolacesc/dockyard/issues/237)) ([5b74416](https://github.com/barnolacesc/dockyard/commit/5b7441650749205026c9316c49f2f03db976f4c8)), closes [#232](https://github.com/barnolacesc/dockyard/issues/232)
* **ui:** enlarge sidebar usage text/icons and modernize Help view ([879b675](https://github.com/barnolacesc/dockyard/commit/879b67552b9c68b04c710b5e6036082d1e5c18e8))
* unify workstream status colors across sidebar and rail ([5c0bb30](https://github.com/barnolacesc/dockyard/commit/5c0bb308230be592e56f5e0bf1febabb60f0378b))
* unify workstream status colors across sidebar and rail ([e1aaf53](https://github.com/barnolacesc/dockyard/commit/e1aaf532fc9b75667c48f799bb5a20217d2e6409))
* update stale keyboard shortcut references across UI and docs ([#371](https://github.com/barnolacesc/dockyard/issues/371)) ([911d311](https://github.com/barnolacesc/dockyard/commit/911d31173ee51c842234415d704678b5d7674893))
* **updater:** harden in-app self-update ([a63dc08](https://github.com/barnolacesc/dockyard/commit/a63dc08d419818554b4a57800243f4812a130867))
* **updater:** harden self-update against divergent branches and dirty artifacts ([c5f824e](https://github.com/barnolacesc/dockyard/commit/c5f824eac2a6ab168485341b7cbb42fd5d8652af))
* upload dSYMs to Sentry so crash reports are symbolicated ([#131](https://github.com/barnolacesc/dockyard/issues/131)) ([7f4f2b9](https://github.com/barnolacesc/dockyard/commit/7f4f2b9cc80efbd7e0e35b1d62da7b5a50aaf9ff))
* use heap-allocated C strings for ghostty env vars ([#159](https://github.com/barnolacesc/dockyard/issues/159)) ([3c66311](https://github.com/barnolacesc/dockyard/commit/3c6631153e95322e78baa490f5618564fb7889bc))
* use interactive login shell (-lic) for tool version manager support ([#243](https://github.com/barnolacesc/dockyard/issues/243)) ([d48ee31](https://github.com/barnolacesc/dockyard/commit/d48ee3131ca760cfe2876bddb2c4a8ec2b2370b1))
* use local entitlements to bypass library validation in dev release builds ([#280](https://github.com/barnolacesc/dockyard/issues/280)) ([2f8161c](https://github.com/barnolacesc/dockyard/commit/2f8161cb99efb4e811eb58c7582453acbe65a8c2)), closes [#279](https://github.com/barnolacesc/dockyard/issues/279)
* use login shell for agent and tmux commands to load user PATH ([#174](https://github.com/barnolacesc/dockyard/issues/174)) ([debcaad](https://github.com/barnolacesc/dockyard/commit/debcaad4bb195ff070fcab0507839592c9826459))
* use remote tracking ref for worktree creation instead of updating local main ([#404](https://github.com/barnolacesc/dockyard/issues/404)) ([5da6b98](https://github.com/barnolacesc/dockyard/commit/5da6b98d8eca3903d624e85fc49b61cc3c1686a5)), closes [#393](https://github.com/barnolacesc/dockyard/issues/393)
* **website:** improve footer and nav responsiveness ([#357](https://github.com/barnolacesc/dockyard/issues/357)) ([d96557f](https://github.com/barnolacesc/dockyard/commit/d96557f2e839722a33b8e18f2d96f7591852f929))
* **website:** link changelog versions to GitHub releases instead of diffs ([#164](https://github.com/barnolacesc/dockyard/issues/164)) ([7f0ccd9](https://github.com/barnolacesc/dockyard/commit/7f0ccd99922f3973943ff18a4ab2c0fa57350a1f))
* **website:** prevent horizontal scroll on mobile Safari ([#218](https://github.com/barnolacesc/dockyard/issues/218)) ([8e68359](https://github.com/barnolacesc/dockyard/commit/8e683590c89c5498222c72dd761b901a9c7934f0))
* **workstream:** serialize background setup to prevent detection deadlock ([518ea32](https://github.com/barnolacesc/dockyard/commit/518ea3291a9d2cb8e2935589216ea582ef1845b4))
* **worktrees:** avoid prune prompt for newly created workstreams ([#384](https://github.com/barnolacesc/dockyard/issues/384)) ([a7d89d1](https://github.com/barnolacesc/dockyard/commit/a7d89d14aa5d79aca09124e16675de84300db41a))
* wrap preloaded setup script in login shell ([#143](https://github.com/barnolacesc/dockyard/issues/143)) ([a263d35](https://github.com/barnolacesc/dockyard/commit/a263d35f94a7befdaa19e6922bd88b57ddb5e2a7))


### Refactoring

* **archiver:** clean up agent-state and claude-settings files ([b15765a](https://github.com/barnolacesc/dockyard/commit/b15765acd6f07a52ad520cda5c49e47b3410c3aa))
* **ci:** embed Sparkle public key in project.yml ([#147](https://github.com/barnolacesc/dockyard/issues/147)) ([6465fb7](https://github.com/barnolacesc/dockyard/commit/6465fb7258e490a1f663432f8938e3b0c3c82278))
* **ci:** embed Sparkle public key in project.yml ([#147](https://github.com/barnolacesc/dockyard/issues/147)) ([f7870fa](https://github.com/barnolacesc/dockyard/commit/f7870fabe94d26be60d52bcb054822743fefbe86))
* generate Info.plist via XcodeGen and versions.json at deploy time ([#141](https://github.com/barnolacesc/dockyard/issues/141)) ([c1d624b](https://github.com/barnolacesc/dockyard/commit/c1d624b9f5f3192b20213917bdfd33b8c936a153))
* rebuild Sparkle changelog from CHANGELOG.md on every release ([#430](https://github.com/barnolacesc/dockyard/issues/430)) ([51d9c92](https://github.com/barnolacesc/dockyard/commit/51d9c922f2e8a5823fe95a0c46a0d058b324f53c))
* remove legacy JSON file migration code ([#93](https://github.com/barnolacesc/dockyard/issues/93)) ([#122](https://github.com/barnolacesc/dockyard/issues/122)) ([3b5041c](https://github.com/barnolacesc/dockyard/commit/3b5041ca4f6bca93aa09ef722c3544be1904298d))
* remove ScriptLogger and move logging toggle to privacy section ([#216](https://github.com/barnolacesc/dockyard/issues/216)) ([3858229](https://github.com/barnolacesc/dockyard/commit/385822910afd9ab3d9ac6b549938d0a6cb144932))
* rename Factory Floor to Dockyard ([d0189e4](https://github.com/barnolacesc/dockyard/commit/d0189e422512409ca063b255e3b27b2288055f82))
* revamp keyboard shortcuts to follow macOS conventions ([#365](https://github.com/barnolacesc/dockyard/issues/365)) ([c18ef6f](https://github.com/barnolacesc/dockyard/commit/c18ef6f3ec0c1b36a06d92f12541eaaa0545dd17))
* **sidebar:** remove Recent/A-Z sort picker ([b7662a2](https://github.com/barnolacesc/dockyard/commit/b7662a2f26cd0eb881c84b5d1144e3a0ef70a913))
* **terminal:** stop clearing attention on focus/typing/mouse ([0b9137e](https://github.com/barnolacesc/dockyard/commit/0b9137e8c294eb7ebc551481814653cf5d98beb5))
* **terminal:** stop posting in-app attention on BEL ([31f8232](https://github.com/barnolacesc/dockyard/commit/31f82322b28ee90f8626de32ccb3986f242d0bfe))
* **ui:** drop orphaned brandAccent after rail unifies on accentColor ([94a22bf](https://github.com/barnolacesc/dockyard/commit/94a22bf1f1cd4465af1b550df1d48b3d3b82aae5))
* **ui:** polish content tools ([c7b322d](https://github.com/barnolacesc/dockyard/commit/c7b322dbbc88ec37e0115716c828c5dd6b623894))
* **ui:** polish navigation surfaces ([43e3f72](https://github.com/barnolacesc/dockyard/commit/43e3f72132aef6f72f9866a054a67bcc49eabbf3))
* **ui:** polish overview and settings ([2fbdaf5](https://github.com/barnolacesc/dockyard/commit/2fbdaf58044302b8f7c55284504f24eb9d798f4b))
* **ui:** polish workspace surfaces ([ee05d5b](https://github.com/barnolacesc/dockyard/commit/ee05d5b64dd7876fdac3584f950544f23c831a62))
* **ui:** remove unused dyCard modifier ([57fb36a](https://github.com/barnolacesc/dockyard/commit/57fb36a9598faeb713dcdfd9b3a2a50d4d444666))
* **workstream:** run setup script in background instead of blocking agent ([5006582](https://github.com/barnolacesc/dockyard/commit/50065820e99c5da1649e6ebd3018a652478a09ab))


### Performance

* avoid shortcut-hint republish on every keystroke ([5aeab29](https://github.com/barnolacesc/dockyard/commit/5aeab29b10d36d843c5fd1e898affae66927155f))
* instant workstream switching ([#377](https://github.com/barnolacesc/dockyard/issues/377)) ([3f987a9](https://github.com/barnolacesc/dockyard/commit/3f987a94cc22c20004eaf84bba58522f3a042fcf))
* reduce SwiftUI main-thread churn from AppEnvironment ([#453](https://github.com/barnolacesc/dockyard/issues/453)) ([6d16635](https://github.com/barnolacesc/dockyard/commit/6d1663532cc75f06bbc0597ef74510b747b74498))
* share SPM package cache across worktrees ([#158](https://github.com/barnolacesc/dockyard/issues/158)) ([e531a5a](https://github.com/barnolacesc/dockyard/commit/e531a5a5aeb5f66db72b8c29141d00d5b4ed80bb))
* show workstream UI instantly during worktree creation ([#258](https://github.com/barnolacesc/dockyard/issues/258)) ([8f31121](https://github.com/barnolacesc/dockyard/commit/8f31121cf49c260b08119c109ab41c1e6c987b85)), closes [#254](https://github.com/barnolacesc/dockyard/issues/254)


### Miscellaneous

* add __pycache__ to .gitignore ([#223](https://github.com/barnolacesc/dockyard/issues/223)) ([015d9ec](https://github.com/barnolacesc/dockyard/commit/015d9ec53554bceead26d10f4973e5891acea72a)), closes [#222](https://github.com/barnolacesc/dockyard/issues/222)
* **build:** stop tracking generated AppCommit.swift ([d03f2f8](https://github.com/barnolacesc/dockyard/commit/d03f2f800e5fd003d2ad860cf41d5afaa4c1f3cc))
* complete dockyard rename and remove sentry crash reporting ([1c446df](https://github.com/barnolacesc/dockyard/commit/1c446dff4130d7e4ba08cab99dca9df9a33de07e))
* **deps:** update actions/checkout action to v6 ([#271](https://github.com/barnolacesc/dockyard/issues/271)) ([0ac67a2](https://github.com/barnolacesc/dockyard/commit/0ac67a28ac9d8bc53a349db69ec48878434b75c5))
* **deps:** update actions/checkout action to v6 ([#305](https://github.com/barnolacesc/dockyard/issues/305)) ([1dc5605](https://github.com/barnolacesc/dockyard/commit/1dc5605a0cd8212e01b11a3c6575aefa6cdcf5ce))
* **deps:** update actions/checkout action to v6 ([#390](https://github.com/barnolacesc/dockyard/issues/390)) ([327844d](https://github.com/barnolacesc/dockyard/commit/327844debdff94e6128ac768da378c2c3e5fcdf6))
* **deps:** update actions/deploy-pages action to v5 ([#187](https://github.com/barnolacesc/dockyard/issues/187)) ([82fa566](https://github.com/barnolacesc/dockyard/commit/82fa566265dcaa9bb4b21d742f1a58162e46b2fc))
* **deps:** update actions/upload-pages-artifact action to v5 ([#437](https://github.com/barnolacesc/dockyard/issues/437)) ([5b2ad22](https://github.com/barnolacesc/dockyard/commit/5b2ad2242f293817aced382b3386d9b08ce26aa1))
* **deps:** update astral-sh/setup-uv action to v7 ([#207](https://github.com/barnolacesc/dockyard/issues/207)) ([8b2cfda](https://github.com/barnolacesc/dockyard/commit/8b2cfda4bbfe0afdbcb6f3965e56e0c9de4608eb))
* **deps:** update astral-sh/setup-uv action to v8 ([#452](https://github.com/barnolacesc/dockyard/issues/452)) ([76752aa](https://github.com/barnolacesc/dockyard/commit/76752aa880890af7aab05ad6b243cd7f50b4b482))
* **deps:** update dependency sentry to v9.10.0 ([#446](https://github.com/barnolacesc/dockyard/issues/446)) ([1917c85](https://github.com/barnolacesc/dockyard/commit/1917c85b6be8712bc344a8c5fbcbce0ad5bc2485))
* **deps:** update dependency sentry to v9.11.0 ([#456](https://github.com/barnolacesc/dockyard/issues/456)) ([4fbd7da](https://github.com/barnolacesc/dockyard/commit/4fbd7da9ac051c60ce05be24e38ef3748a084ea1))
* **deps:** update dependency sentry to v9.12.0 ([#460](https://github.com/barnolacesc/dockyard/issues/460)) ([dca1ee8](https://github.com/barnolacesc/dockyard/commit/dca1ee867bb0d0f7836f96dea0f53253362deae8))
* **deps:** update dependency sparkle to v2.9.1 ([#445](https://github.com/barnolacesc/dockyard/issues/445)) ([18bcdd6](https://github.com/barnolacesc/dockyard/commit/18bcdd6782f23a6eeebf5197438cbcebfabf90ae))
* **deps:** update dependency swift-cmark to v0.7.1 ([#447](https://github.com/barnolacesc/dockyard/issues/447)) ([b278da9](https://github.com/barnolacesc/dockyard/commit/b278da914d2d975dd84e36e27474d7dc97852624))
* **deps:** update dependency vite to v8 ([#435](https://github.com/barnolacesc/dockyard/issues/435)) ([4fac286](https://github.com/barnolacesc/dockyard/commit/4fac286452035f0e92f1f1ff9e325f9ee717a587))
* **deps:** update googleapis/release-please-action action to v5 ([#455](https://github.com/barnolacesc/dockyard/issues/455)) ([bae2bc3](https://github.com/barnolacesc/dockyard/commit/bae2bc332407cb431ab8e55353532aaf4a733962))
* dockyard rename and accumulated features ([d1ea0d8](https://github.com/barnolacesc/dockyard/commit/d1ea0d8a8738f1454216f8032bed67f5830afd25))
* drop internal spec/plan docs before PR ([eba859c](https://github.com/barnolacesc/dockyard/commit/eba859c100cf7a1f119bb437912f0c9f8807b228))
* ignore dirty state in ghostty submodule ([#346](https://github.com/barnolacesc/dockyard/issues/346)) ([400dcc0](https://github.com/barnolacesc/dockyard/commit/400dcc0f09446047a79716c4dec0918d2ef38e69))
* **main:** release 0.1.24 ([#77](https://github.com/barnolacesc/dockyard/issues/77)) ([3848d72](https://github.com/barnolacesc/dockyard/commit/3848d72077da79d95117dc109c6ef89a8ce141b8))
* **main:** release 0.1.25 ([#107](https://github.com/barnolacesc/dockyard/issues/107)) ([334ae29](https://github.com/barnolacesc/dockyard/commit/334ae29b0f3bf0b8f69351897926b749b1a6a4e9))
* **main:** release 0.1.26 ([#109](https://github.com/barnolacesc/dockyard/issues/109)) ([c80d86b](https://github.com/barnolacesc/dockyard/commit/c80d86b94e0ed6e178cf3524dd19b0f56db020e2))
* **main:** release 0.1.27 ([#111](https://github.com/barnolacesc/dockyard/issues/111)) ([dfe5e38](https://github.com/barnolacesc/dockyard/commit/dfe5e38411fec3a2894b95a2d8173bb4c190299d))
* **main:** release 0.1.28 ([#116](https://github.com/barnolacesc/dockyard/issues/116)) ([1fc32d4](https://github.com/barnolacesc/dockyard/commit/1fc32d4d04a005c702861687a52eaf0563d4e713))
* **main:** release 0.1.29 ([#118](https://github.com/barnolacesc/dockyard/issues/118)) ([e5d598f](https://github.com/barnolacesc/dockyard/commit/e5d598fe80ce1ef8d607f3f82965fa9cdd23b4b8))
* **main:** release 0.1.30 ([#126](https://github.com/barnolacesc/dockyard/issues/126)) ([2b341bc](https://github.com/barnolacesc/dockyard/commit/2b341bc93adeaa0d8747391e1e06000eec6ba45b))
* **main:** release 0.1.31 ([#130](https://github.com/barnolacesc/dockyard/issues/130)) ([4b70c8a](https://github.com/barnolacesc/dockyard/commit/4b70c8aa1d710c6bd8e7f55504f9b91c160171a6))
* **main:** release 0.1.32 ([#132](https://github.com/barnolacesc/dockyard/issues/132)) ([2e7054e](https://github.com/barnolacesc/dockyard/commit/2e7054ecc93b8b143872ccd8ab60f53dfb724989))
* **main:** release 0.1.33 ([#134](https://github.com/barnolacesc/dockyard/issues/134)) ([25c8e41](https://github.com/barnolacesc/dockyard/commit/25c8e41eb65216b36eb82848e77412c538902409))
* **main:** release 0.1.34 ([#136](https://github.com/barnolacesc/dockyard/issues/136)) ([65f7913](https://github.com/barnolacesc/dockyard/commit/65f79132b04e3b58b319533e6accb556b937d91a))
* **main:** release 0.1.35 ([#139](https://github.com/barnolacesc/dockyard/issues/139)) ([2edb527](https://github.com/barnolacesc/dockyard/commit/2edb5274605b3d8f1a4194c7259a49951167519f))
* **main:** release 0.1.36 ([#142](https://github.com/barnolacesc/dockyard/issues/142)) ([1cb5bc0](https://github.com/barnolacesc/dockyard/commit/1cb5bc0541cea733f0685612848a52ca72ddfa8c))
* **main:** release 0.1.37 ([#144](https://github.com/barnolacesc/dockyard/issues/144)) ([2fe2877](https://github.com/barnolacesc/dockyard/commit/2fe2877a6f4ac1f1f292b4dc29e0a0e45c6d2f2b))
* **main:** release 0.1.38 ([#146](https://github.com/barnolacesc/dockyard/issues/146)) ([47888b3](https://github.com/barnolacesc/dockyard/commit/47888b3a6d24f25730c3345c3d0501246669200a))
* **main:** release 0.1.39 ([#155](https://github.com/barnolacesc/dockyard/issues/155)) ([c9c5250](https://github.com/barnolacesc/dockyard/commit/c9c52509064fe707bab556c7d2c6ca772da30adb))
* **main:** release 0.1.40 ([#157](https://github.com/barnolacesc/dockyard/issues/157)) ([3bea521](https://github.com/barnolacesc/dockyard/commit/3bea52142c5c7ba8eb093b9fc8ef6f806150f457))
* **main:** release 0.1.41 ([#162](https://github.com/barnolacesc/dockyard/issues/162)) ([2044668](https://github.com/barnolacesc/dockyard/commit/204466804fcc8af1f276e4562839c32b9f9418a2))
* **main:** release 0.1.42 ([#169](https://github.com/barnolacesc/dockyard/issues/169)) ([913d88b](https://github.com/barnolacesc/dockyard/commit/913d88bbe0989087a9cfeff5b65a1033c77d24c0))
* **main:** release 0.1.43 ([#176](https://github.com/barnolacesc/dockyard/issues/176)) ([d76f139](https://github.com/barnolacesc/dockyard/commit/d76f1391061825c9a195d269c3fdc45fce00a999))
* **main:** release 0.1.44 ([#178](https://github.com/barnolacesc/dockyard/issues/178)) ([8c66b3e](https://github.com/barnolacesc/dockyard/commit/8c66b3e65e01242a6641c84143288375bd90edc1))
* **main:** release 0.1.45 ([#180](https://github.com/barnolacesc/dockyard/issues/180)) ([0a2a423](https://github.com/barnolacesc/dockyard/commit/0a2a42324941640da1b4654ea936d6580a21f2c6))
* **main:** release 0.1.46 ([#190](https://github.com/barnolacesc/dockyard/issues/190)) ([b2ebfb5](https://github.com/barnolacesc/dockyard/commit/b2ebfb5ddabc867a983d967906225f2e840526e8))
* **main:** release 0.1.47 ([#197](https://github.com/barnolacesc/dockyard/issues/197)) ([f379d05](https://github.com/barnolacesc/dockyard/commit/f379d05f7e1ca18a8a03ade5a16abc59b81cb302))
* **main:** release 0.1.48 ([#202](https://github.com/barnolacesc/dockyard/issues/202)) ([e21cf55](https://github.com/barnolacesc/dockyard/commit/e21cf55a9f4316b83a44f1be89f0b43fdc7970b8))
* **main:** release 0.1.49 ([#210](https://github.com/barnolacesc/dockyard/issues/210)) ([1cf3b7a](https://github.com/barnolacesc/dockyard/commit/1cf3b7a57b74562391a69d8fb683b1ad7e527163))
* **main:** release 0.1.50 ([#239](https://github.com/barnolacesc/dockyard/issues/239)) ([e6a8f44](https://github.com/barnolacesc/dockyard/commit/e6a8f44525223f76743b35317779fddeda3b2f3e))
* **main:** release 0.1.51 ([#249](https://github.com/barnolacesc/dockyard/issues/249)) ([e1f06fe](https://github.com/barnolacesc/dockyard/commit/e1f06fe93e8e4ab8b60c009b5c9b891f12416100))
* **main:** release 0.1.52 ([#251](https://github.com/barnolacesc/dockyard/issues/251)) ([5e42923](https://github.com/barnolacesc/dockyard/commit/5e429234aab37c348fdad9f1f56cec0385aed568))
* **main:** release 0.1.53 ([#260](https://github.com/barnolacesc/dockyard/issues/260)) ([9e041a0](https://github.com/barnolacesc/dockyard/commit/9e041a00865e3b20a2acd628c70c3a5d5eec0cbe))
* **main:** release 0.1.54 ([#276](https://github.com/barnolacesc/dockyard/issues/276)) ([72529c2](https://github.com/barnolacesc/dockyard/commit/72529c20f94cc9ada853ecd2187148696c62a7e9))
* **main:** release 0.1.55 ([#278](https://github.com/barnolacesc/dockyard/issues/278)) ([cfaed98](https://github.com/barnolacesc/dockyard/commit/cfaed98941eaea7e8b53f70028aed1d542b841f7))
* **main:** release 0.1.56 ([#281](https://github.com/barnolacesc/dockyard/issues/281)) ([e3bd873](https://github.com/barnolacesc/dockyard/commit/e3bd873aa9ccd8c4423a02877a7387624316a1bd))
* **main:** release 0.1.57 ([#286](https://github.com/barnolacesc/dockyard/issues/286)) ([337e544](https://github.com/barnolacesc/dockyard/commit/337e5443236ba15d6a2266cdb3b1220c9d8e90d0))
* **main:** release 0.1.58 ([#288](https://github.com/barnolacesc/dockyard/issues/288)) ([b846552](https://github.com/barnolacesc/dockyard/commit/b846552d3d5d48181432cb74450d09a0fec39f6f))
* **main:** release 0.1.59 ([#290](https://github.com/barnolacesc/dockyard/issues/290)) ([a636558](https://github.com/barnolacesc/dockyard/commit/a636558cd22031fe890ead786245ff6e821c8d3e))
* **main:** release 0.1.60 ([#292](https://github.com/barnolacesc/dockyard/issues/292)) ([1b0df16](https://github.com/barnolacesc/dockyard/commit/1b0df160bebf11dd4aa4d872717cb90f9374888f))
* **main:** release 0.1.61 ([#294](https://github.com/barnolacesc/dockyard/issues/294)) ([b4402b0](https://github.com/barnolacesc/dockyard/commit/b4402b071b6017bfe84db1063ee6b53fbfef0213))
* **main:** release 0.1.62 ([#296](https://github.com/barnolacesc/dockyard/issues/296)) ([a307e3a](https://github.com/barnolacesc/dockyard/commit/a307e3a3166e5835ddfa57302fbdaf2ae6fe6016))
* **main:** release 0.1.63 ([#298](https://github.com/barnolacesc/dockyard/issues/298)) ([f68bd09](https://github.com/barnolacesc/dockyard/commit/f68bd09b9cd7ac65a3dc3a04cc93fb82b04534f0))
* **main:** release 0.1.64 ([#311](https://github.com/barnolacesc/dockyard/issues/311)) ([cb3d3d9](https://github.com/barnolacesc/dockyard/commit/cb3d3d96cd284136c904c344d36176d56695a750))
* **main:** release 0.1.65 ([#326](https://github.com/barnolacesc/dockyard/issues/326)) ([3fb96b7](https://github.com/barnolacesc/dockyard/commit/3fb96b71bb260f5747bcd21770335e423d634150))
* **main:** release 0.1.66 ([#351](https://github.com/barnolacesc/dockyard/issues/351)) ([a4d7bd6](https://github.com/barnolacesc/dockyard/commit/a4d7bd63359ac3b2ab062bf0f721ae3f0addff08))
* **main:** release 0.1.67 ([#379](https://github.com/barnolacesc/dockyard/issues/379)) ([e1a42f2](https://github.com/barnolacesc/dockyard/commit/e1a42f2f29b34d108e8bb9fb0c3783b45bc27f48))
* **main:** release 0.1.68 ([#391](https://github.com/barnolacesc/dockyard/issues/391)) ([136f7be](https://github.com/barnolacesc/dockyard/commit/136f7bea7d625782eac24fe9f44a7b1d7a8b3e48))
* **main:** release 0.1.69 ([#414](https://github.com/barnolacesc/dockyard/issues/414)) ([5387b8d](https://github.com/barnolacesc/dockyard/commit/5387b8d0a99d279d27a921b3b77473b430d649f1))
* **main:** release 0.1.70 ([#417](https://github.com/barnolacesc/dockyard/issues/417)) ([3e8faf0](https://github.com/barnolacesc/dockyard/commit/3e8faf0944eb2cfa68b0f567abe830221bde967e))
* **main:** release 0.1.71 ([#419](https://github.com/barnolacesc/dockyard/issues/419)) ([ba2675c](https://github.com/barnolacesc/dockyard/commit/ba2675c714dde9ff0bf3d4bb752afc0d31546732))
* **main:** release 0.1.72 ([#422](https://github.com/barnolacesc/dockyard/issues/422)) ([2ff7d13](https://github.com/barnolacesc/dockyard/commit/2ff7d13d1e39b66e5d3b9ceee672f1a5d88f3d0a))
* **main:** release 0.1.73 ([#426](https://github.com/barnolacesc/dockyard/issues/426)) ([3a6ffd9](https://github.com/barnolacesc/dockyard/commit/3a6ffd940c31d8ae567ca905cd775f6bbc3bed71))
* **main:** release 0.1.74 ([#429](https://github.com/barnolacesc/dockyard/issues/429)) ([b277e40](https://github.com/barnolacesc/dockyard/commit/b277e40bc26efe7c92c86bdd377453be40e42580))
* **main:** release 0.1.75 ([#438](https://github.com/barnolacesc/dockyard/issues/438)) ([ec588ef](https://github.com/barnolacesc/dockyard/commit/ec588ef86832d66d9879a6fecf8647a270d85755))
* move Dockyard site URLs to dockyard.barnola.net ([a23bf09](https://github.com/barnolacesc/dockyard/commit/a23bf09c81686305d8a9cc73ead56e21476a84b2))
* move Dockyard site URLs to dockyard.barnola.net ([4ebf8d9](https://github.com/barnolacesc/dockyard/commit/4ebf8d92ac432b909c082713c3acc770c105a108))
* remove deploy-website action (upstream only) ([9f0e306](https://github.com/barnolacesc/dockyard/commit/9f0e3067bf69876dfce3fe3a7268f0245b1089c6))
* remove design spec and plan from repo ([9074343](https://github.com/barnolacesc/dockyard/commit/90743430e64b2d0b0cda9279b601d68f85fce2f6))
* remove update banner from sidebar ([90ee450](https://github.com/barnolacesc/dockyard/commit/90ee450e6598e044e942299947ef405776c27a77))
* remove upstream FactoryFloor references and dead links ([cfa1004](https://github.com/barnolacesc/dockyard/commit/cfa1004476842661c18dad9d51346161cfef9b9d))
* remove upstream FactoryFloor references and dead links ([510c3c6](https://github.com/barnolacesc/dockyard/commit/510c3c615a82a7e8e5a917720dfa4af88af26a91))
* rename .factoryfloor.json to .dockyard.json and add run script for dev testing ([35c95b6](https://github.com/barnolacesc/dockyard/commit/35c95b6c4fbefdd85fb1b48beb66fce3a0bb784a))
* rename application to Dockyard ([95a35b1](https://github.com/barnolacesc/dockyard/commit/95a35b19bc430d25d38b7374aeb9612d6dc43d77))
* rename display and bundle name to Dockyard ([25d6957](https://github.com/barnolacesc/dockyard/commit/25d69578962d85019509f50efb31db98b22db975))
* resolve merge conflicts in PR 7 ([bb40364](https://github.com/barnolacesc/dockyard/commit/bb403645730a9374e2a69c3c73471730abe6a55a))
* resolve merge conflicts in PR 8 ([6e468df](https://github.com/barnolacesc/dockyard/commit/6e468df44a063ef51f9704283ce281f0ca64e2d3))
* resolve merge conflicts in PR 9 by deleting files ([49eec8e](https://github.com/barnolacesc/dockyard/commit/49eec8ed7f043b3bca1104aa2c2dc7805adfa7f8))
* revert build artifact AppCommit.swift ([30f56bb](https://github.com/barnolacesc/dockyard/commit/30f56bb62f0d02c70b40d241be7e61649a978cfc))
* update AppCommit hash ([3149102](https://github.com/barnolacesc/dockyard/commit/314910212b4aab78d68f5f8ca37ea25de1ac39d0))
* update AppCommit hash ([e642c65](https://github.com/barnolacesc/dockyard/commit/e642c657a3750a4df213377c11c260d33c11113b))
* update versions.json to v0.1.26 ([0776e67](https://github.com/barnolacesc/dockyard/commit/0776e678857a34597729058bd7b25a49ffced837))
* update versions.json to v0.1.27 ([2daee40](https://github.com/barnolacesc/dockyard/commit/2daee401eed245da006fe552f3ce64b8eecb7842))
* update versions.json to v0.1.28 ([1507e37](https://github.com/barnolacesc/dockyard/commit/1507e37d77a4e65753793b8e23abe2215a90bddc))
* update versions.json to v0.1.29 ([4649027](https://github.com/barnolacesc/dockyard/commit/4649027154a37bd29fd256193ad8170ddfd800ed))
* update versions.json to v0.1.30 ([a319936](https://github.com/barnolacesc/dockyard/commit/a31993680a3a5f5ed6abb9b8f2bd7064ccb2a696))
* update versions.json to v0.1.31 ([5b0cbbe](https://github.com/barnolacesc/dockyard/commit/5b0cbbea2197b50b8da6d5f020735c825d49a165))
* update versions.json to v0.1.32 ([a5a400b](https://github.com/barnolacesc/dockyard/commit/a5a400bd6f8ba7848fd304a187943729b973dedf))
* update versions.json to v0.1.33 ([27ea914](https://github.com/barnolacesc/dockyard/commit/27ea91456cf15ec4d83429e8e0f8e0e15dceb745))
* update versions.json to v0.1.34 ([4b58179](https://github.com/barnolacesc/dockyard/commit/4b58179dae5c2343039dbe2cc1a907d76df78cdc))
* update versions.json to v0.1.35 ([4e0a3ac](https://github.com/barnolacesc/dockyard/commit/4e0a3ac0b8411d4380660ebcce7564ef243df083))


### Documentation

* add architecture and security review, updated for v0.1.65 ([#355](https://github.com/barnolacesc/dockyard/issues/355)) ([46013da](https://github.com/barnolacesc/dockyard/commit/46013da22f1782587ff8fb1544a3b428d7b40051))
* add codex usage meter design ([a9e738f](https://github.com/barnolacesc/dockyard/commit/a9e738f205713d06cd3df5aadef392a881e3bee6))
* add codex usage meter implementation plan ([b91517f](https://github.com/barnolacesc/dockyard/commit/b91517f30982cda0fd7199e6031bb6bea9172537))
* add collapsible sidebar rail design spec ([5c164c7](https://github.com/barnolacesc/dockyard/commit/5c164c755b37601c0863a9928b255f78af0d0b34))
* add Corner Office and mobile app design docs ([#361](https://github.com/barnolacesc/dockyard/issues/361)) ([e6285a9](https://github.com/barnolacesc/dockyard/commit/e6285a9790442c3b8ec5eb8a7ddf80103d345c5e))
* add daily-driver polish design spec ([8b0a0a8](https://github.com/barnolacesc/dockyard/commit/8b0a0a87b50cb349fa775e4e7e3975cd893edf4f))
* add hybrid adoption strategy to SwiftGitX analysis ([#112](https://github.com/barnolacesc/dockyard/issues/112)) ([668b3cd](https://github.com/barnolacesc/dockyard/commit/668b3cdae7502609409d795ec692474d85460312))
* add per-workstream coding agent design spec ([4866387](https://github.com/barnolacesc/dockyard/commit/48663876cf16eb6beea6eaa6bce53c1c7e1ed78d))
* add repository configuration guide for Factory Floor ([0b271e0](https://github.com/barnolacesc/dockyard/commit/0b271e0472c231b0b39dd4d4864a0577c3619506))
* add security, privacy, threat model, and VRA docs (issue [#48](https://github.com/barnolacesc/dockyard/issues/48) phase 2) ([8c90885](https://github.com/barnolacesc/dockyard/commit/8c908853492c0e5a3490afe4f323bcf0129cf891))
* add sidebar manual reorder design spec ([281c693](https://github.com/barnolacesc/dockyard/commit/281c693b094310cf0329db3cde3ffd80c6a351f5))
* add sidebar status colors design spec ([215f66e](https://github.com/barnolacesc/dockyard/commit/215f66e05bf6ddac0dc04e59f75988a6aee52d1a))
* add spec for Create PR/Commit via live agent ([3ed2991](https://github.com/barnolacesc/dockyard/commit/3ed29911338161b6bebb9aa3e86509a8f1f1b021))
* add SwiftGitX feasibility analysis ([#110](https://github.com/barnolacesc/dockyard/issues/110)) ([2970473](https://github.com/barnolacesc/dockyard/commit/297047352b56e656ae618829dcfb2463ea3add61))
* add terminal editor (nvim) design spec ([854f71d](https://github.com/barnolacesc/dockyard/commit/854f71d487f7234dba9e43a9c64ea628ce1348f2))
* add terminal resilience design doc ([#219](https://github.com/barnolacesc/dockyard/issues/219)) ([06ab89a](https://github.com/barnolacesc/dockyard/commit/06ab89ad0ba0a14f6250ea77e1e6a6246da4da1d))
* add terminal spawning architecture reference ([#217](https://github.com/barnolacesc/dockyard/issues/217)) ([77b11c3](https://github.com/barnolacesc/dockyard/commit/77b11c3c21ae58dc7f592ffa20b651f0d1282c5c))
* add translation contribution guide and sponsor page updates ([#356](https://github.com/barnolacesc/dockyard/issues/356)) ([67e4add](https://github.com/barnolacesc/dockyard/commit/67e4addc4faefd733b7d0dba4b25aa6952afc043))
* add workspace tab preservation design spec ([81ef7d7](https://github.com/barnolacesc/dockyard/commit/81ef7d719095b94030910d798613b0042c30e4b4))
* add workspace UX improvements design spec (split pane + info tab git stats) ([f8429f7](https://github.com/barnolacesc/dockyard/commit/f8429f774f3534287cfe41a0f4db514682161319))
* add workstream stage pills design spec ([c575ba4](https://github.com/barnolacesc/dockyard/commit/c575ba41c5a59c2ddbfd4697ff9a3f2bfd6d6961))
* audit agent portability gaps ([5b1052d](https://github.com/barnolacesc/dockyard/commit/5b1052d27e1d1fa7f56d826ae16d2d950c63ef5a))
* awesome lists submission guide and README install improvements ([#179](https://github.com/barnolacesc/dockyard/issues/179)) ([ae855a1](https://github.com/barnolacesc/dockyard/commit/ae855a1d0c8314aeb10f5039b9672ef0615e7c31))
* clarify Sentry was already removed ([4055d1c](https://github.com/barnolacesc/dockyard/commit/4055d1ca826d5299b6c562225fbb376fbaacd4e1))
* design spec for reliable agent state indicator ([b8b772f](https://github.com/barnolacesc/dockyard/commit/b8b772f2d712a4f8131c474e1540e791ad7777c5))
* document .factoryfloor.json script configuration ([#259](https://github.com/barnolacesc/dockyard/issues/259)) ([d52c0a2](https://github.com/barnolacesc/dockyard/commit/d52c0a2878a273c75118b950c7cb295d5c2b334a)), closes [#255](https://github.com/barnolacesc/dockyard/issues/255)
* document Hugo AllTranslations bug in AGENTS.md ([#345](https://github.com/barnolacesc/dockyard/issues/345)) ([abbc136](https://github.com/barnolacesc/dockyard/commit/abbc1365a6bcb9d57c6741f61e418b52e6df5954))
* document tmux external access for [#396](https://github.com/barnolacesc/dockyard/issues/396) ([#401](https://github.com/barnolacesc/dockyard/issues/401)) ([16af5cf](https://github.com/barnolacesc/dockyard/commit/16af5cfa5b90fb799545464521a6abbb7ae1299d))
* implementation plan for agent-state indicator ([ef61374](https://github.com/barnolacesc/dockyard/commit/ef61374130189da4efd3acefcca040a57bd8bb9c))
* plan VRA phase 1 app hardening ([deae0cf](https://github.com/barnolacesc/dockyard/commit/deae0cf949cf1ac8a394bbb86115dae12fe6c5d6))
* reference for sidebar row and workspace toolbar ([94dd194](https://github.com/barnolacesc/dockyard/commit/94dd1944171b6fb4393c497c722a3b095f41c35d))
* remove agent-state spec and plan from tracked tree ([d2177d4](https://github.com/barnolacesc/dockyard/commit/d2177d449f9c01a6b4c5aea6e68d514a874402e8))
* replace CLI-centric Get Started with in-app workflow ([#181](https://github.com/barnolacesc/dockyard/issues/181)) ([dd6347d](https://github.com/barnolacesc/dockyard/commit/dd6347d48a125f0d391e8a1d9272c93b26fff327))
* security, privacy, threat model, and VRA docs (issue [#48](https://github.com/barnolacesc/dockyard/issues/48) phase 2) ([071ea17](https://github.com/barnolacesc/dockyard/commit/071ea17088bdad737ff05b5fff3e7f17077145e3))
* **sidebar:** document rail shortcut ([376d047](https://github.com/barnolacesc/dockyard/commit/376d04794630749c3ab5149020b551ab309129f7))
* spec agent permission modes ([5bc7a53](https://github.com/barnolacesc/dockyard/commit/5bc7a53e9cf5753ea63be5e82f8c66d5a984cdc4))
* spec for cmd-hold shortcut hints ([92ed7fd](https://github.com/barnolacesc/dockyard/commit/92ed7fdb850bdf3b10b4eec6e744b10a4a030c34))
* spec VRA readiness hardening (issue [#48](https://github.com/barnolacesc/dockyard/issues/48)) ([ed6315c](https://github.com/barnolacesc/dockyard/commit/ed6315c76c9bd55c3561ee7e089837c672d3f7ff))
* sync keyboard shortcuts and update supported languages ([06068cf](https://github.com/barnolacesc/dockyard/commit/06068cf0c49c3b005b24d3b9f261950423215350))
* sync keyboard shortcuts and update supported languages ([ced09c3](https://github.com/barnolacesc/dockyard/commit/ced09c32f6389943730d042955cc42ca500605fc))
* sync localized shortcuts for external browser/terminal ([745139c](https://github.com/barnolacesc/dockyard/commit/745139c1107f08ed77b4c186e65a44a86e3c7553))
* **todo:** add sidebar, cmd+n, and browser integration tasks ([8864358](https://github.com/barnolacesc/dockyard/commit/8864358d740732bc4fcbaac8b60cfdd049418848))
* **todo:** mark completed items, document deferred CDP scope ([b8e32d0](https://github.com/barnolacesc/dockyard/commit/b8e32d084ef2327f39fb742830e52acb1ac7f225))
* **todo:** mark daily-driver polish items done ([c9a0acd](https://github.com/barnolacesc/dockyard/commit/c9a0acd4509a643d0c8f20f7a2fc14d70d229aee))
* track VRA phase progress in TODO ([098f11f](https://github.com/barnolacesc/dockyard/commit/098f11f488c71592ae21c514d2559660147aaac2))
* update awesome lists tracking table with submission status ([#182](https://github.com/barnolacesc/dockyard/issues/182)) ([a91bee1](https://github.com/barnolacesc/dockyard/commit/a91bee19e6900cd572bc5da698d454c47908feff))
* **website:** translate docs to Catalan, Spanish, and Swedish ([#344](https://github.com/barnolacesc/dockyard/issues/344)) ([b0794b6](https://github.com/barnolacesc/dockyard/commit/b0794b676a85abefbb431bff8a5a80485fb1b2d6)), closes [#340](https://github.com/barnolacesc/dockyard/issues/340)


### CI/CD

* add PR build/test gate, CodeQL, Dependabot; pin actions by SHA (issue [#48](https://github.com/barnolacesc/dockyard/issues/48) phase 3) ([7ade115](https://github.com/barnolacesc/dockyard/commit/7ade1156bb6bf25b20d834e4c6780581762c7d21))
* allow revert as a conventional PR title type ([#463](https://github.com/barnolacesc/dockyard/issues/463)) ([009971c](https://github.com/barnolacesc/dockyard/commit/009971c7d6a765f7f4669cd0a2c2b06c2cca1a79))
* build and test via dev.sh so CI matches the documented local path ([3e12dc5](https://github.com/barnolacesc/dockyard/commit/3e12dc592769a928c99cb27283e0618c03e67a6c))
* build ghostty with pinned-version flags; guard against partial cache ([913934a](https://github.com/barnolacesc/dockyard/commit/913934a0fb6311a46669a22c3a1c766cd962ed5f))
* fix build warnings and improve CI caching ([#154](https://github.com/barnolacesc/dockyard/issues/154)) ([1c2db0b](https://github.com/barnolacesc/dockyard/commit/1c2db0b6d18e5c059aa72b14e705e4df6f88297c))
* macos-15 runner with Xcode 26.2 selected, matching local toolchain ([6a81c5c](https://github.com/barnolacesc/dockyard/commit/6a81c5cf96e0fdf812d370f5a9d591e289360b87))
* make Ghostty compat test manual-only and arm64-only ([#165](https://github.com/barnolacesc/dockyard/issues/165)) ([2e56331](https://github.com/barnolacesc/dockyard/commit/2e56331d3d5648969a5ce0b8794016f4a76d78a1))
* PR build/test gate, CodeQL, Dependabot, SHA-pinned actions (issue [#48](https://github.com/barnolacesc/dockyard/issues/48) phase 3) ([52c1adc](https://github.com/barnolacesc/dockyard/commit/52c1adc6f5985ab685195b05a495e874d6eb60e0))
* remove claude code github actions ([7235cd3](https://github.com/barnolacesc/dockyard/commit/7235cd3ccc2aa1d5a58734c8db8d960505938a3e))
* remove release workflow (upstream-only pipeline) ([22e54f4](https://github.com/barnolacesc/dockyard/commit/22e54f4c9b64df6860d8d3d3a4c3edf7b6590b25))
* restore release pipeline (release-please + DMG build) ([87e1777](https://github.com/barnolacesc/dockyard/commit/87e17778038041b1c9de1b5c69027c5c7477fae0))
* restore release pipeline with release-please and DMG build ([0206a86](https://github.com/barnolacesc/dockyard/commit/0206a866dfd350474ba5d3443ffbe545be3ddc85))
* run on macos-26 to match the Xcode 26 toolchain the code targets ([2a33e0c](https://github.com/barnolacesc/dockyard/commit/2a33e0c9a0b9a0aca819b28fdd135b4529b3d26e))
* skip ghostty macOS app bundle build; only the xcframework is needed ([d698417](https://github.com/barnolacesc/dockyard/commit/d6984172ba0c8bc7a38b97e1c3732925788db6fd))
* validate PR titles as conventional commits ([#462](https://github.com/barnolacesc/dockyard/issues/462)) ([5207d20](https://github.com/barnolacesc/dockyard/commit/5207d2030937c3c3478441acf862baea984dbd71))

## [0.1.75](https://github.com/barnolacesc/dockyard/compare/v0.1.74...v0.1.75) (2026-04-13)


### Bug Fixes

* **deps:** update dependency monaco-editor to v30.0.1 ([#434](https://github.com/barnolacesc/dockyard/issues/434)) ([972fa25](https://github.com/barnolacesc/dockyard/commit/972fa25353350dd9e484b555c50dd64894dd9587))
* group Monaco VSCode packages in Renovate config ([#439](https://github.com/barnolacesc/dockyard/issues/439)) ([02e9569](https://github.com/barnolacesc/dockyard/commit/02e9569ad980d3c61070dd9b25da826353746b36)), closes [#436](https://github.com/barnolacesc/dockyard/issues/436)


### Miscellaneous

* **deps:** update actions/upload-pages-artifact action to v5 ([#437](https://github.com/barnolacesc/dockyard/issues/437)) ([5b2ad22](https://github.com/barnolacesc/dockyard/commit/5b2ad2242f293817aced382b3386d9b08ce26aa1))
* **deps:** update dependency vite to v8 ([#435](https://github.com/barnolacesc/dockyard/issues/435)) ([4fac286](https://github.com/barnolacesc/dockyard/commit/4fac286452035f0e92f1f1ff9e325f9ee717a587))

## [0.1.74](https://github.com/barnolacesc/dockyard/compare/v0.1.73...v0.1.74) (2026-04-13)


### Bug Fixes

* **deps:** update dependency @codingame/monaco-vscode-standalone-typescript-language-features to v30.0.1 ([#427](https://github.com/barnolacesc/dockyard/issues/427)) ([0f8f342](https://github.com/barnolacesc/dockyard/commit/0f8f3425148fcbebc43f60fbc66a630d807425c6))
* **deps:** update dependency @codingame/monaco-vscode-textmate-service-override to v30.0.1 ([#428](https://github.com/barnolacesc/dockyard/issues/428)) ([bdaf790](https://github.com/barnolacesc/dockyard/commit/bdaf79023b939604603c78b6a21b0ee51332b225))
* **deps:** update dependency @codingame/monaco-vscode-theme-service-override to v30.0.1 ([#432](https://github.com/barnolacesc/dockyard/issues/432)) ([cbb8137](https://github.com/barnolacesc/dockyard/commit/cbb8137e5831b987d034287f7f3d4f678204d30f))


### Refactoring

* rebuild Sparkle changelog from CHANGELOG.md on every release ([#430](https://github.com/barnolacesc/dockyard/issues/430)) ([51d9c92](https://github.com/barnolacesc/dockyard/commit/51d9c922f2e8a5823fe95a0c46a0d058b324f53c))

## [0.1.73](https://github.com/barnolacesc/dockyard/compare/v0.1.72...v0.1.73) (2026-04-13)


### Bug Fixes

* deduplicate versions and filter noise in Sparkle changelog ([#425](https://github.com/barnolacesc/dockyard/issues/425)) ([30c48d9](https://github.com/barnolacesc/dockyard/commit/30c48d985ac3005582e8257862e8df4e2114089d))

## [0.1.72](https://github.com/barnolacesc/dockyard/compare/v0.1.71...v0.1.72) (2026-04-13)


### Bug Fixes

* **ci:** download appcast from previous release, not latest ([#423](https://github.com/barnolacesc/dockyard/issues/423)) ([062b328](https://github.com/barnolacesc/dockyard/commit/062b328ed43e0db770fdb8f3b67e0fe644c9f405))
* **deps:** update dependency @codingame/monaco-vscode-standalone-html-language-features to v30.0.1 ([#420](https://github.com/barnolacesc/dockyard/issues/420)) ([20517fd](https://github.com/barnolacesc/dockyard/commit/20517fd05a4054ceca73154cf61b527a1d260a31))
* **deps:** update dependency @codingame/monaco-vscode-standalone-json-language-features to v30.0.1 ([#421](https://github.com/barnolacesc/dockyard/issues/421)) ([821c6b6](https://github.com/barnolacesc/dockyard/commit/821c6b6c28e64f1a044a15d76a3c5a662dd7a65f))
* DMG skyline clipped by Finder status bar ([#424](https://github.com/barnolacesc/dockyard/issues/424)) ([c087cb9](https://github.com/barnolacesc/dockyard/commit/c087cb9ede4313aaa3f0f6fcb21739cf73ffc2b3))

## [0.1.71](https://github.com/barnolacesc/dockyard/compare/v0.1.70...v0.1.71) (2026-04-13)


### Features

* show cumulative changelog in update popover ([#418](https://github.com/barnolacesc/dockyard/issues/418)) ([12caa50](https://github.com/barnolacesc/dockyard/commit/12caa50d83bdcc7e585ec722fd243de1ce8b041d))

## [0.1.70](https://github.com/barnolacesc/dockyard/compare/v0.1.69...v0.1.70) (2026-04-13)


### Bug Fixes

* **ci:** increase Node heap size for Monaco editor build ([#416](https://github.com/barnolacesc/dockyard/issues/416)) ([ed37bdb](https://github.com/barnolacesc/dockyard/commit/ed37bdbf2ee8df457a7a4d967b10a7ed33e24ef9))

## [0.1.69](https://github.com/barnolacesc/dockyard/compare/v0.1.68...v0.1.69) (2026-04-13)


### Bug Fixes

* **ci:** build Monaco editor before xcodegen in release workflow ([#415](https://github.com/barnolacesc/dockyard/issues/415)) ([ff7907f](https://github.com/barnolacesc/dockyard/commit/ff7907fa39f33af6c8c4a289033fae4d91e4f42e))
* **deps:** update dependency @codingame/monaco-vscode-languages-service-override to v30.0.1 ([#412](https://github.com/barnolacesc/dockyard/issues/412)) ([55acef4](https://github.com/barnolacesc/dockyard/commit/55acef4169279f00c1e07ecc04e279cdb655fac7))
* **deps:** update dependency @codingame/monaco-vscode-standalone-css-language-features to v30.0.1 ([#413](https://github.com/barnolacesc/dockyard/issues/413)) ([522052a](https://github.com/barnolacesc/dockyard/commit/522052a7565ada24dcf416d21fb9e4cab0065516))

## [0.1.68](https://github.com/barnolacesc/dockyard/compare/v0.1.67...v0.1.68) (2026-04-13)


### Features

* add activity indicators and compact sidebar layout ([#406](https://github.com/barnolacesc/dockyard/issues/406)) ([e5fcb7e](https://github.com/barnolacesc/dockyard/commit/e5fcb7ee83c61e6eed3e8aa0456c1e9610738364)), closes [#399](https://github.com/barnolacesc/dockyard/issues/399)
* add file editor with Monaco integration ([#389](https://github.com/barnolacesc/dockyard/issues/389)) ([969d5c1](https://github.com/barnolacesc/dockyard/commit/969d5c10e6d9f0b2f5405ed48e5f1b582ca20e8f))
* consolidate GitHub actions into contextual dropdown ([#405](https://github.com/barnolacesc/dockyard/issues/405)) ([fbfaabf](https://github.com/barnolacesc/dockyard/commit/fbfaabff259af0a4e9dd8082131b803b7016f7ee)), closes [#398](https://github.com/barnolacesc/dockyard/issues/398)
* credit contributors in release changelog entries ([#410](https://github.com/barnolacesc/dockyard/issues/410)) ([47817e9](https://github.com/barnolacesc/dockyard/commit/47817e954a90c0bf3b59004341a9986e2d4bf9ba))
* reorganize workspace tabs with Info as first tab ([#407](https://github.com/barnolacesc/dockyard/issues/407)) ([83cacaa](https://github.com/barnolacesc/dockyard/commit/83cacaaa6c989e27d70c8a310fb353decb88674d)), closes [#400](https://github.com/barnolacesc/dockyard/issues/400)


### Bug Fixes

* auto-focus terminal when selecting workstream from sidebar ([#402](https://github.com/barnolacesc/dockyard/issues/402)) ([b87395c](https://github.com/barnolacesc/dockyard/commit/b87395c6cff7f4f33db05a7d6f31d4d092896df3)), closes [#394](https://github.com/barnolacesc/dockyard/issues/394)
* **deps:** update dependency @codingame/monaco-vscode-all-language-default-extensions to v30.0.1 ([#408](https://github.com/barnolacesc/dockyard/issues/408)) ([5b7a85f](https://github.com/barnolacesc/dockyard/commit/5b7a85f79ce63fae62186ac968d98adae574c4e6))
* **deps:** update dependency @codingame/monaco-vscode-api to v30.0.1 ([#409](https://github.com/barnolacesc/dockyard/issues/409)) ([a8e7f45](https://github.com/barnolacesc/dockyard/commit/a8e7f45786c779dab7dc0b2479deaf2898b06e33))
* rename Abandon PR to Close PR to match GitHub terminology ([#403](https://github.com/barnolacesc/dockyard/issues/403)) ([061a6c3](https://github.com/barnolacesc/dockyard/commit/061a6c3e7bff1fb708e5c8c04faee8b6727275f3)), closes [#397](https://github.com/barnolacesc/dockyard/issues/397)
* show correct shortcut numbers on closeable tabs ([#392](https://github.com/barnolacesc/dockyard/issues/392)) ([e9d4c3f](https://github.com/barnolacesc/dockyard/commit/e9d4c3fab3f6d8f55a904f952d75f5a437319459)), closes [#387](https://github.com/barnolacesc/dockyard/issues/387)
* use remote tracking ref for worktree creation instead of updating local main ([#404](https://github.com/barnolacesc/dockyard/issues/404)) ([5da6b98](https://github.com/barnolacesc/dockyard/commit/5da6b98d8eca3903d624e85fc49b61cc3c1686a5)), closes [#393](https://github.com/barnolacesc/dockyard/issues/393)
* **worktrees:** avoid prune prompt for newly created workstreams ([#384](https://github.com/barnolacesc/dockyard/issues/384)) ([a7d89d1](https://github.com/barnolacesc/dockyard/commit/a7d89d14aa5d79aca09124e16675de84300db41a))


### Miscellaneous

* **deps:** update actions/checkout action to v6 ([#390](https://github.com/barnolacesc/dockyard/issues/390)) ([327844d](https://github.com/barnolacesc/dockyard/commit/327844debdff94e6128ac768da378c2c3e5fcdf6))


### Documentation

* document tmux external access for [#396](https://github.com/barnolacesc/dockyard/issues/396) ([#401](https://github.com/barnolacesc/dockyard/issues/401)) ([16af5cf](https://github.com/barnolacesc/dockyard/commit/16af5cfa5b90fb799545464521a6abbb7ae1299d))

## [0.1.67](https://github.com/barnolacesc/dockyard/compare/v0.1.66...v0.1.67) (2026-04-08)


### Features

* add German (de) localization for app and website ([#383](https://github.com/barnolacesc/dockyard/issues/383)) ([20d82a8](https://github.com/barnolacesc/dockyard/commit/20d82a8bf871d281ab2abf7bfcb7d8a775a39227))
* prioritize task description over generated name across all views ([#380](https://github.com/barnolacesc/dockyard/issues/380)) ([45e66d4](https://github.com/barnolacesc/dockyard/commit/45e66d46393ab143aa6ec6fefe60ab8b44cbed7c))
* setup script as blocking gate, tmux restore, menu cleanup ([#382](https://github.com/barnolacesc/dockyard/issues/382)) ([15d74b1](https://github.com/barnolacesc/dockyard/commit/15d74b19c6fbbd8c593e178792d4166fb4a4c7d1))


### Bug Fixes

* remove web-browser entitlement that requires Apple approval ([#378](https://github.com/barnolacesc/dockyard/issues/378)) ([31c0578](https://github.com/barnolacesc/dockyard/commit/31c0578f862b7e49dda044be1f8b7c9a3c2d4456))
* set manual signing and remove redundant debug entitlements ([#381](https://github.com/barnolacesc/dockyard/issues/381)) ([2881455](https://github.com/barnolacesc/dockyard/commit/28814551982b8ce72d4e6fe6cb94aa4a8a06b0c8))

## [0.1.66](https://github.com/barnolacesc/dockyard/compare/v0.1.65...v0.1.66) (2026-04-08)


### Features

* add emdash config support, DY_DEFAULT_BRANCH, and compatibility env var aliases ([#367](https://github.com/barnolacesc/dockyard/issues/367)) ([1bd820c](https://github.com/barnolacesc/dockyard/commit/1bd820c20e85f04b20c649764ce3f2670c590233))
* add setting to restrict agent filesystem writes to worktree ([#358](https://github.com/barnolacesc/dockyard/issues/358)) ([188d1ec](https://github.com/barnolacesc/dockyard/commit/188d1ecc1bf80fe6f7b201dcb2b6a66a7b204a13))
* redesign workstream info page with native macOS grouped form ([#360](https://github.com/barnolacesc/dockyard/issues/360)) ([6ed3ac9](https://github.com/barnolacesc/dockyard/commit/6ed3ac951944ec612e6afaeb21b7f7c3d97cda2f))
* show workstream description tooltip on sidebar hover ([#350](https://github.com/barnolacesc/dockyard/issues/350)) ([a89d090](https://github.com/barnolacesc/dockyard/commit/a89d090e42d35786840de2d211693dddbb47a71a))
* sync terminal color scheme with system dark/light mode ([#362](https://github.com/barnolacesc/dockyard/issues/362)) ([a6dd299](https://github.com/barnolacesc/dockyard/commit/a6dd299c2fc3280d95847df51846fbd8447bae57)), closes [#359](https://github.com/barnolacesc/dockyard/issues/359)
* update main branch and clean up after purging a workstream ([#369](https://github.com/barnolacesc/dockyard/issues/369)) ([f20b13c](https://github.com/barnolacesc/dockyard/commit/f20b13c14f5aed4776cb6315c51bcccd9ea21aeb))


### Bug Fixes

* **browser:** enable passkey support in embedded browser ([#366](https://github.com/barnolacesc/dockyard/issues/366)) ([e940ffa](https://github.com/barnolacesc/dockyard/commit/e940ffac87aa5df41142e19edf05873312a7516c))
* keep workstream views alive across rapid Cmd+[/] switching ([#372](https://github.com/barnolacesc/dockyard/issues/372)) ([48642ab](https://github.com/barnolacesc/dockyard/commit/48642ab80d7cbd348d59e12025e507bb4d1e8120))
* preserve run terminal visibility across workstream switching ([#375](https://github.com/barnolacesc/dockyard/issues/375)) ([2a9d37b](https://github.com/barnolacesc/dockyard/commit/2a9d37b05458076bea9e9449d28d2b58832ee8f0))
* revert ZStack-all-workstreams to single active TerminalContainerView ([#374](https://github.com/barnolacesc/dockyard/issues/374)) ([e68cb0e](https://github.com/barnolacesc/dockyard/commit/e68cb0e2c08845fcb521809e14dabd45a049047f))
* separate debug entitlements to fix ad-hoc signed builds ([#368](https://github.com/barnolacesc/dockyard/issues/368)) ([c155ca4](https://github.com/barnolacesc/dockyard/commit/c155ca4d5a101476452fa3c26b1fa7967782096b))
* toolbar duplication and SourceKit-LSP false positives in worktrees ([#373](https://github.com/barnolacesc/dockyard/issues/373)) ([3bae95b](https://github.com/barnolacesc/dockyard/commit/3bae95b2b6ab81b06ec8fe4a28a44bd1980b2233))
* update stale keyboard shortcut references across UI and docs ([#371](https://github.com/barnolacesc/dockyard/issues/371)) ([911d311](https://github.com/barnolacesc/dockyard/commit/911d31173ee51c842234415d704678b5d7674893))
* **website:** improve footer and nav responsiveness ([#357](https://github.com/barnolacesc/dockyard/issues/357)) ([d96557f](https://github.com/barnolacesc/dockyard/commit/d96557f2e839722a33b8e18f2d96f7591852f929))


### Refactoring

* revamp keyboard shortcuts to follow macOS conventions ([#365](https://github.com/barnolacesc/dockyard/issues/365)) ([c18ef6f](https://github.com/barnolacesc/dockyard/commit/c18ef6f3ec0c1b36a06d92f12541eaaa0545dd17))


### Performance

* instant workstream switching ([#377](https://github.com/barnolacesc/dockyard/issues/377)) ([3f987a9](https://github.com/barnolacesc/dockyard/commit/3f987a94cc22c20004eaf84bba58522f3a042fcf))


### Documentation

* add architecture and security review, updated for v0.1.65 ([#355](https://github.com/barnolacesc/dockyard/issues/355)) ([46013da](https://github.com/barnolacesc/dockyard/commit/46013da22f1782587ff8fb1544a3b428d7b40051))
* add Corner Office and mobile app design docs ([#361](https://github.com/barnolacesc/dockyard/issues/361)) ([e6285a9](https://github.com/barnolacesc/dockyard/commit/e6285a9790442c3b8ec5eb8a7ddf80103d345c5e))
* add translation contribution guide and sponsor page updates ([#356](https://github.com/barnolacesc/dockyard/issues/356)) ([67e4add](https://github.com/barnolacesc/dockyard/commit/67e4addc4faefd733b7d0dba4b25aa6952afc043))

## [0.1.65](https://github.com/barnolacesc/dockyard/compare/v0.1.64...v0.1.65) (2026-04-03)


### Features

* add Open on GitHub button for projects with GitHub remotes ([#330](https://github.com/barnolacesc/dockyard/issues/330)) ([9c7c7f5](https://github.com/barnolacesc/dockyard/commit/9c7c7f5dcd28c12059c16018b6d0f483d4bc175c))
* Cmd+Click opens links in external browser and fix HTTP redirects ([#331](https://github.com/barnolacesc/dockyard/issues/331)) ([599253a](https://github.com/barnolacesc/dockyard/commit/599253a66066cc1ae4b586a3d04392bc7d9f7db2))
* display agent-generated task descriptions in sidebar ([#336](https://github.com/barnolacesc/dockyard/issues/336)) ([6bac1fe](https://github.com/barnolacesc/dockyard/commit/6bac1fe9d625cd9710dd58433f9b79a867cca8b8))
* make run play icons clickable and style center start button ([#328](https://github.com/barnolacesc/dockyard/issues/328)) ([0007372](https://github.com/barnolacesc/dockyard/commit/0007372a18fb6e6a729ec39102602b2340fd8fe2))
* show task description in workstream title subtitle ([#339](https://github.com/barnolacesc/dockyard/issues/339)) ([3b475a9](https://github.com/barnolacesc/dockyard/commit/3b475a9e1de70060033e9257b03c043662e83964))
* **website:** add docs section, issue templates, and improve site navigation ([#342](https://github.com/barnolacesc/dockyard/issues/342)) ([a20d0f0](https://github.com/barnolacesc/dockyard/commit/a20d0f0ce7f38c995cdfed8374e0cba456bd536f)), closes [#338](https://github.com/barnolacesc/dockyard/issues/338)


### Bug Fixes

* re-sort sidebar projects when workstream activity updates lastAccessedAt ([#327](https://github.com/barnolacesc/dockyard/issues/327)) ([0005ed6](https://github.com/barnolacesc/dockyard/commit/0005ed624fc45ad87843a4960e6e59dadfe37c10))
* refresh git repo cache immediately when project is added via drag-drop ([#325](https://github.com/barnolacesc/dockyard/issues/325)) ([6921180](https://github.com/barnolacesc/dockyard/commit/692118070cf0254143ab297151aca7afb2489399))


### Miscellaneous

* ignore dirty state in ghostty submodule ([#346](https://github.com/barnolacesc/dockyard/issues/346)) ([400dcc0](https://github.com/barnolacesc/dockyard/commit/400dcc0f09446047a79716c4dec0918d2ef38e69))


### Documentation

* document Hugo AllTranslations bug in AGENTS.md ([#345](https://github.com/barnolacesc/dockyard/issues/345)) ([abbc136](https://github.com/barnolacesc/dockyard/commit/abbc1365a6bcb9d57c6741f61e418b52e6df5954))
* **website:** translate docs to Catalan, Spanish, and Swedish ([#344](https://github.com/barnolacesc/dockyard/issues/344)) ([b0794b6](https://github.com/barnolacesc/dockyard/commit/b0794b676a85abefbb431bff8a5a80485fb1b2d6)), closes [#340](https://github.com/barnolacesc/dockyard/issues/340)

## [0.1.64](https://github.com/barnolacesc/dockyard/compare/v0.1.63...v0.1.64) (2026-04-03)


### Features

* add Reveal in Finder and Open in External Terminal to sidebar context menus ([#310](https://github.com/barnolacesc/dockyard/issues/310)) ([775e188](https://github.com/barnolacesc/dockyard/commit/775e188b4b85706e59ed70e6782dca4e7b0aef1c))
* adopt existing worktrees as workstreams and enrich worktree status ([#313](https://github.com/barnolacesc/dockyard/issues/313)) ([7f09a3f](https://github.com/barnolacesc/dockyard/commit/7f09a3f4074e802478e4a67be10e551456a179b6))
* background fetch of origin default branch every 2 minutes ([#320](https://github.com/barnolacesc/dockyard/issues/320)) ([cd73dc5](https://github.com/barnolacesc/dockyard/commit/cd73dc5dd8b7ed722e420001834ed1ce8729ffed))
* collapse doc tabs by default and pin to bottom of info views ([#315](https://github.com/barnolacesc/dockyard/issues/315)) ([7c38c6e](https://github.com/barnolacesc/dockyard/commit/7c38c6eb55c50c947a4b07143e35c0cff26e8974))
* detect merged PRs and show archive prompt for completed workstreams ([#316](https://github.com/barnolacesc/dockyard/issues/316)) ([4c062ad](https://github.com/barnolacesc/dockyard/commit/4c062ad5f7b5d2b0a598058b7a6b1df1df346ddc))
* support drag-and-drop of files and text onto embedded terminal ([#312](https://github.com/barnolacesc/dockyard/issues/312)) ([1d568a6](https://github.com/barnolacesc/dockyard/commit/1d568a6602e9368a34396e780a4054e57e5957ab))


### Bug Fixes

* differentiate merged vs open PRs and make PR badges clickable in worktree list ([#321](https://github.com/barnolacesc/dockyard/issues/321)) ([58d9c73](https://github.com/barnolacesc/dockyard/commit/58d9c7385156090d7a329c2c973b076e81735b97))
* Fish 4.0 shell escaping breaks tmux and agent launch ([#324](https://github.com/barnolacesc/dockyard/issues/324)) ([323d136](https://github.com/barnolacesc/dockyard/commit/323d136350d1bd803f446d78031403765acb7b69))
* init ghostty submodule properly instead of symlinking entire directory ([#323](https://github.com/barnolacesc/dockyard/issues/323)) ([702f786](https://github.com/barnolacesc/dockyard/commit/702f7867a634311eeff068e8674480add57da143)), closes [#322](https://github.com/barnolacesc/dockyard/issues/322)
* persist quick action runner across workstream navigation ([#317](https://github.com/barnolacesc/dockyard/issues/317)) ([3c04488](https://github.com/barnolacesc/dockyard/commit/3c0448804f373d5d91d8339be1347b3453cd8940))
* preserve active tab when cycling workstreams with Cmd+Shift+[/] ([#318](https://github.com/barnolacesc/dockyard/issues/318)) ([e4547be](https://github.com/barnolacesc/dockyard/commit/e4547be28a8d708996f2437450518b07588c075c))
* skip submodule dirty checks in git status ([#314](https://github.com/barnolacesc/dockyard/issues/314)) ([8ae6395](https://github.com/barnolacesc/dockyard/commit/8ae6395a24ad4a096a7fc2be8ba95e8f02af2203))

## [0.1.63](https://github.com/barnolacesc/dockyard/compare/v0.1.62...v0.1.63) (2026-04-02)


### Features

* quick actions, workspace UI improvements, and settings redesign ([#307](https://github.com/barnolacesc/dockyard/issues/307)) ([3842c21](https://github.com/barnolacesc/dockyard/commit/3842c21dd4be4877f82ed35b4e232a42b6c34857))


### Bug Fixes

* cache isGitRepo and port state to avoid main-thread I/O in sidebar ([#299](https://github.com/barnolacesc/dockyard/issues/299)) ([1a9999f](https://github.com/barnolacesc/dockyard/commit/1a9999f109d4f1a43480424ea85f95aeb972dc84))
* check Ghostty resources exist before building ([#297](https://github.com/barnolacesc/dockyard/issues/297)) ([c89ca5a](https://github.com/barnolacesc/dockyard/commit/c89ca5a2c1b22b472427a605eadc2d1683bb982c)), closes [#284](https://github.com/barnolacesc/dockyard/issues/284)
* detect CLI tools in fish shell and Nix environments ([#300](https://github.com/barnolacesc/dockyard/issues/300)) ([2c2c5b1](https://github.com/barnolacesc/dockyard/commit/2c2c5b1e624fc284e9d86443b7066c8134e87ba1))
* PR number formatting and worktree zig-out symlink ([#301](https://github.com/barnolacesc/dockyard/issues/301)) ([d9b3a9b](https://github.com/barnolacesc/dockyard/commit/d9b3a9b68fd072a9d545fa254cdccee9111eab12))
* sidebar branch name delay and improve workstream row content ([#306](https://github.com/barnolacesc/dockyard/issues/306)) ([86b83cf](https://github.com/barnolacesc/dockyard/commit/86b83cfa62b70a941db72b16d55fcca5a9756346))


### Miscellaneous

* **deps:** update actions/checkout action to v6 ([#305](https://github.com/barnolacesc/dockyard/issues/305)) ([1dc5605](https://github.com/barnolacesc/dockyard/commit/1dc5605a0cd8212e01b11a3c6575aefa6cdcf5ce))

## [0.1.62](https://github.com/barnolacesc/dockyard/compare/v0.1.61...v0.1.62) (2026-04-01)


### Bug Fixes

* retry GitHub release asset uploads ([#295](https://github.com/barnolacesc/dockyard/issues/295)) ([f37aa7f](https://github.com/barnolacesc/dockyard/commit/f37aa7fbeab771937a8999ae191389a3041ac48d))

## [0.1.61](https://github.com/barnolacesc/dockyard/compare/v0.1.60...v0.1.61) (2026-04-01)


### Bug Fixes

* handle notification delivery callback off main thread ([#293](https://github.com/barnolacesc/dockyard/issues/293)) ([d31f06f](https://github.com/barnolacesc/dockyard/commit/d31f06fcb42113e420fabb820d7104d237026157))

## [0.1.60](https://github.com/barnolacesc/dockyard/compare/v0.1.59...v0.1.60) (2026-04-01)


### Bug Fixes

* remove sendable requirement from notification request protocol ([#291](https://github.com/barnolacesc/dockyard/issues/291)) ([337ff89](https://github.com/barnolacesc/dockyard/commit/337ff893ede250ac3f8ccaa65d863696eaf0b14f))

## [0.1.59](https://github.com/barnolacesc/dockyard/compare/v0.1.58...v0.1.59) (2026-04-01)


### Bug Fixes

* avoid main-actor notification callback crash ([#289](https://github.com/barnolacesc/dockyard/issues/289)) ([ec03f7d](https://github.com/barnolacesc/dockyard/commit/ec03f7d7cd2b1fcce5713de683b84b0060eb2d79))

## [0.1.58](https://github.com/barnolacesc/dockyard/compare/v0.1.57...v0.1.58) (2026-04-01)


### Bug Fixes

* handle notification authorization on main thread ([#287](https://github.com/barnolacesc/dockyard/issues/287)) ([6376d3a](https://github.com/barnolacesc/dockyard/commit/6376d3a78e9a630f0bdf4a4d97811d9c18d0f9aa))

## [0.1.57](https://github.com/barnolacesc/dockyard/compare/v0.1.56...v0.1.57) (2026-04-01)


### Bug Fixes

* **ci:** cache ghostty share dirs needed by xcodegen ([#285](https://github.com/barnolacesc/dockyard/issues/285)) ([7b243c3](https://github.com/barnolacesc/dockyard/commit/7b243c30e3f2d1dd5e1111099f2388e9e8b9177d))

## [0.1.56](https://github.com/barnolacesc/dockyard/compare/v0.1.55...v0.1.56) (2026-04-01)


### Bug Fixes

* align local release script signing with CI workflow ([#282](https://github.com/barnolacesc/dockyard/issues/282)) ([76a0dcf](https://github.com/barnolacesc/dockyard/commit/76a0dcfb7ceaba7d2db25614a1da33d39f3a13d2))
* bundle ghostty terminfo and shell integration in app resources ([#283](https://github.com/barnolacesc/dockyard/issues/283)) ([bd4ea71](https://github.com/barnolacesc/dockyard/commit/bd4ea712cec51ae8d750dfc12afb10500e722eec))
* use local entitlements to bypass library validation in dev release builds ([#280](https://github.com/barnolacesc/dockyard/issues/280)) ([2f8161c](https://github.com/barnolacesc/dockyard/commit/2f8161cb99efb4e811eb58c7582453acbe65a8c2)), closes [#279](https://github.com/barnolacesc/dockyard/issues/279)

## [0.1.55](https://github.com/barnolacesc/dockyard/compare/v0.1.54...v0.1.55) (2026-03-31)


### Bug Fixes

* move notification authorization to applicationDidFinishLaunching ([#277](https://github.com/barnolacesc/dockyard/issues/277)) ([6085ffd](https://github.com/barnolacesc/dockyard/commit/6085ffd0e0ed57d2ec82f579964c4499281285af)), closes [#274](https://github.com/barnolacesc/dockyard/issues/274)

## [0.1.54](https://github.com/barnolacesc/dockyard/compare/v0.1.53...v0.1.54) (2026-03-31)


### Bug Fixes

* dispatch notification authorization handler to main thread ([#275](https://github.com/barnolacesc/dockyard/issues/275)) ([fee40fc](https://github.com/barnolacesc/dockyard/commit/fee40fc4a99acc49d0243ed7d863927af6872202)), closes [#274](https://github.com/barnolacesc/dockyard/issues/274)

## [0.1.53](https://github.com/barnolacesc/dockyard/compare/v0.1.52...v0.1.53) (2026-03-31)


### Features

* auto-fetch origin/main before worktree creation ([#257](https://github.com/barnolacesc/dockyard/issues/257)) ([cfa8dc6](https://github.com/barnolacesc/dockyard/commit/cfa8dc640decdad5d7816f6a3826f79c5370885a)), closes [#253](https://github.com/barnolacesc/dockyard/issues/253)
* handle ghostty desktop notifications and bell actions ([#264](https://github.com/barnolacesc/dockyard/issues/264)) ([fde32f5](https://github.com/barnolacesc/dockyard/commit/fde32f563e40bb00643dc0721043c774b3b1ef04))
* support conductor.json and superset config as script fallbacks ([#261](https://github.com/barnolacesc/dockyard/issues/261)) ([0a4f0bc](https://github.com/barnolacesc/dockyard/commit/0a4f0bc32c522b6053d843df1c3c0cc7f5076894)), closes [#256](https://github.com/barnolacesc/dockyard/issues/256)


### Bug Fixes

* enable desktop notifications by adding UNUserNotificationCenterDelegate ([#269](https://github.com/barnolacesc/dockyard/issues/269)) ([0c5d9f1](https://github.com/barnolacesc/dockyard/commit/0c5d9f14edd352a9f84af8cafa476d2f2fca637f))
* match ghostty trackpad scroll speed and momentum ([#263](https://github.com/barnolacesc/dockyard/issues/263)) ([60996a2](https://github.com/barnolacesc/dockyard/commit/60996a2e26a8fae0df891e51babbfe527a2bba81)), closes [#262](https://github.com/barnolacesc/dockyard/issues/262)
* prevent user tmux config from leaking into sessions ([#272](https://github.com/barnolacesc/dockyard/issues/272)) ([c7ccef9](https://github.com/barnolacesc/dockyard/commit/c7ccef93ed8236a6bcbb8ee277c6c1ffe4fa24b7))
* resolve build error and warnings in ContentView and TerminalApp ([#265](https://github.com/barnolacesc/dockyard/issues/265)) ([06d476d](https://github.com/barnolacesc/dockyard/commit/06d476d7fb54bd2d4d9b643fb13ad378824f93f2))
* respawn agent in tmux mode when process exits ([#267](https://github.com/barnolacesc/dockyard/issues/267)) ([f8e54a1](https://github.com/barnolacesc/dockyard/commit/f8e54a1c32152c064748540ed95550201824706f))
* revert worktree-create hook to symlink only xcframework ([#273](https://github.com/barnolacesc/dockyard/issues/273)) ([9ed32b5](https://github.com/barnolacesc/dockyard/commit/9ed32b5584ba69ce097bb7c8f10123b8a9568151))
* scope tmux respawn hook to agent sessions only ([#268](https://github.com/barnolacesc/dockyard/issues/268)) ([e4b57af](https://github.com/barnolacesc/dockyard/commit/e4b57af886f826acc73b30c1dd4c857ff2d7aaf4))
* show explicit desktop notifications even when app is active ([#266](https://github.com/barnolacesc/dockyard/issues/266)) ([f0b04ca](https://github.com/barnolacesc/dockyard/commit/f0b04caa4ab9bbda5c02b731ecf82184fb2ac301))


### Performance

* show workstream UI instantly during worktree creation ([#258](https://github.com/barnolacesc/dockyard/issues/258)) ([8f31121](https://github.com/barnolacesc/dockyard/commit/8f31121cf49c260b08119c109ab41c1e6c987b85)), closes [#254](https://github.com/barnolacesc/dockyard/issues/254)


### Miscellaneous

* **deps:** update actions/checkout action to v6 ([#271](https://github.com/barnolacesc/dockyard/issues/271)) ([0ac67a2](https://github.com/barnolacesc/dockyard/commit/0ac67a28ac9d8bc53a349db69ec48878434b75c5))


### Documentation

* document .dockyard.json script configuration ([#259](https://github.com/barnolacesc/dockyard/issues/259)) ([d52c0a2](https://github.com/barnolacesc/dockyard/commit/d52c0a2878a273c75118b950c7cb295d5c2b334a)), closes [#255](https://github.com/barnolacesc/dockyard/issues/255)

## [0.1.52](https://github.com/barnolacesc/dockyard/compare/v0.1.51...v0.1.52) (2026-03-31)


### Bug Fixes

* create empty initial commit on git init to enable worktrees ([#252](https://github.com/barnolacesc/dockyard/issues/252)) ([656e5f3](https://github.com/barnolacesc/dockyard/commit/656e5f38a80530fa037b898b6a4a2cc4c0703961))
* prefer login shell PATH for tool detection ([#250](https://github.com/barnolacesc/dockyard/issues/250)) ([407683d](https://github.com/barnolacesc/dockyard/commit/407683dccfcb27f3b00f30a989dc0b216a54b331))

## [0.1.51](https://github.com/barnolacesc/dockyard/compare/v0.1.50...v0.1.51) (2026-03-31)


### Bug Fixes

* stop overriding PATH and redirecting stderr in agent launch ([#248](https://github.com/barnolacesc/dockyard/issues/248)) ([cbc1d19](https://github.com/barnolacesc/dockyard/commit/cbc1d194999e706abbbb324dea71330ae5ae46ab))

## [0.1.50](https://github.com/barnolacesc/dockyard/compare/v0.1.49...v0.1.50) (2026-03-31)


### Features

* improve terminal spawning resilience ([#235](https://github.com/barnolacesc/dockyard/issues/235)) ([8313c13](https://github.com/barnolacesc/dockyard/commit/8313c13a03134c3800248c06a520afa7cee73c2d))
* improve update experience for Homebrew users ([#246](https://github.com/barnolacesc/dockyard/issues/246)) ([c4db1d2](https://github.com/barnolacesc/dockyard/commit/c4db1d2b8fce6d2ca8f6967ac2d1a6d54d810418))
* per-workstream debug log files for launches ([#247](https://github.com/barnolacesc/dockyard/issues/247)) ([5c156f5](https://github.com/barnolacesc/dockyard/commit/5c156f5b27d9029d270b71dbd236a7aeab5b7ff0))
* **website:** add download button to /get/ page ([#240](https://github.com/barnolacesc/dockyard/issues/240)) ([3f1b212](https://github.com/barnolacesc/dockyard/commit/3f1b212fdbdd18aee032053a16642271fe793fb8)), closes [#231](https://github.com/barnolacesc/dockyard/issues/231)


### Bug Fixes

* consolidate settings from 7 sections to 4 ([#242](https://github.com/barnolacesc/dockyard/issues/242)) ([9607073](https://github.com/barnolacesc/dockyard/commit/9607073d1155333d6c2270ac61b78b005728f361)), closes [#233](https://github.com/barnolacesc/dockyard/issues/233)
* fade onboarding content so skyline remains visible in small windows ([#245](https://github.com/barnolacesc/dockyard/issues/245)) ([c0b998c](https://github.com/barnolacesc/dockyard/commit/c0b998c81827e0321f1cff9dc3e5e8e2ee03eb45))
* increase DMG window height so skyline is visible ([#238](https://github.com/barnolacesc/dockyard/issues/238)) ([79e9a32](https://github.com/barnolacesc/dockyard/commit/79e9a32919973d639418d06a71929a0e83f2c360)), closes [#230](https://github.com/barnolacesc/dockyard/issues/230)
* resolve compiler warnings in Launcher, BrowserView, and Updater ([#241](https://github.com/barnolacesc/dockyard/issues/241)) ([645ea15](https://github.com/barnolacesc/dockyard/commit/645ea15efdfd3e7a6424eff7a958fa2e5ebb04af)), closes [#228](https://github.com/barnolacesc/dockyard/issues/228)
* trigger Sparkle update from sidebar instead of opening website ([#237](https://github.com/barnolacesc/dockyard/issues/237)) ([5b74416](https://github.com/barnolacesc/dockyard/commit/5b7441650749205026c9316c49f2f03db976f4c8)), closes [#232](https://github.com/barnolacesc/dockyard/issues/232)
* use interactive login shell (-lic) for tool version manager support ([#243](https://github.com/barnolacesc/dockyard/issues/243)) ([d48ee31](https://github.com/barnolacesc/dockyard/commit/d48ee3131ca760cfe2876bddb2c4a8ec2b2370b1))

## [0.1.49](https://github.com/barnolacesc/dockyard/compare/v0.1.48...v0.1.49) (2026-03-30)


### Features

* add launch at login toggle in Settings ([#227](https://github.com/barnolacesc/dockyard/issues/227)) ([6c5dd43](https://github.com/barnolacesc/dockyard/commit/6c5dd43e957001e675a9ba4ebb5fa92ab1744baa)), closes [#224](https://github.com/barnolacesc/dockyard/issues/224)
* direct DMG download and styled installer ([#225](https://github.com/barnolacesc/dockyard/issues/225)) ([8fbafdf](https://github.com/barnolacesc/dockyard/commit/8fbafdfd7d1fc3dc0fa3c45de8d943b17d95b3cb))


### Bug Fixes

* disable update checker in debug builds ([#209](https://github.com/barnolacesc/dockyard/issues/209)) ([ddb0e54](https://github.com/barnolacesc/dockyard/commit/ddb0e54414eaf84e82af172e5758025843af75a4))
* match WKUIDelegate completion handler signatures for concurrency ([#212](https://github.com/barnolacesc/dockyard/issues/212)) ([9d807a5](https://github.com/barnolacesc/dockyard/commit/9d807a5213049db058ca715c3d0b2c961a4d1944))
* read Sparkle changelog from CHANGELOG.md instead of GitHub release ([#221](https://github.com/barnolacesc/dockyard/issues/221)) ([087afee](https://github.com/barnolacesc/dockyard/commit/087afee420dd88c7028870e5a571c8a19066b511))
* resolve LSP false positives for conditionally compiled AppConstants ([#213](https://github.com/barnolacesc/dockyard/issues/213)) ([a105cf6](https://github.com/barnolacesc/dockyard/commit/a105cf6964f123743a9b0abf6b2bf5e463c86763)), closes [#211](https://github.com/barnolacesc/dockyard/issues/211)
* run worktree build in background to speed up creation ([#214](https://github.com/barnolacesc/dockyard/issues/214)) ([a2ed834](https://github.com/barnolacesc/dockyard/commit/a2ed83426974ec7a962e59a0e29d6e1c9c0adf5b))
* **website:** prevent horizontal scroll on mobile Safari ([#218](https://github.com/barnolacesc/dockyard/issues/218)) ([8e68359](https://github.com/barnolacesc/dockyard/commit/8e683590c89c5498222c72dd761b901a9c7934f0))


### Refactoring

* remove ScriptLogger and move logging toggle to privacy section ([#216](https://github.com/barnolacesc/dockyard/issues/216)) ([3858229](https://github.com/barnolacesc/dockyard/commit/385822910afd9ab3d9ac6b549938d0a6cb144932))


### Miscellaneous

* add __pycache__ to .gitignore ([#223](https://github.com/barnolacesc/dockyard/issues/223)) ([015d9ec](https://github.com/barnolacesc/dockyard/commit/015d9ec53554bceead26d10f4973e5891acea72a)), closes [#222](https://github.com/barnolacesc/dockyard/issues/222)


### Documentation

* add terminal resilience design doc ([#219](https://github.com/barnolacesc/dockyard/issues/219)) ([06ab89a](https://github.com/barnolacesc/dockyard/commit/06ab89ad0ba0a14f6250ea77e1e6a6246da4da1d))
* add terminal spawning architecture reference ([#217](https://github.com/barnolacesc/dockyard/issues/217)) ([77b11c3](https://github.com/barnolacesc/dockyard/commit/77b11c3c21ae58dc7f592ffa20b651f0d1282c5c))

## [0.1.48](https://github.com/barnolacesc/dockyard/compare/v0.1.47...v0.1.48) (2026-03-29)


### Features

* show changelog in Sparkle update window ([#206](https://github.com/barnolacesc/dockyard/issues/206)) ([e32562c](https://github.com/barnolacesc/dockyard/commit/e32562cb719a3a3c674687e47cca89d6fe5bfd90))


### Bug Fixes

* close button on workspace tabs not intercepting clicks ([#208](https://github.com/barnolacesc/dockyard/issues/208)) ([e51bd82](https://github.com/barnolacesc/dockyard/commit/e51bd8233334eb07b0a37fb06dbd1f751683f424))
* close button on workspace tabs not working ([#203](https://github.com/barnolacesc/dockyard/issues/203)) ([571dab4](https://github.com/barnolacesc/dockyard/commit/571dab4ded1d133ef66d262d1537c6e44636a744))
* create logs directory before revealing in Finder ([#201](https://github.com/barnolacesc/dockyard/issues/201)) ([86b8344](https://github.com/barnolacesc/dockyard/commit/86b83444ad8cfa52e93f23d6233feaca0b3208fc))
* hide add-workstream button for non-git projects ([#204](https://github.com/barnolacesc/dockyard/issues/204)) ([af30344](https://github.com/barnolacesc/dockyard/commit/af30344d62018e5015936a92576a799d6f67134d))
* inject login shell PATH into terminal environment ([#205](https://github.com/barnolacesc/dockyard/issues/205)) ([2aa33aa](https://github.com/barnolacesc/dockyard/commit/2aa33aa111cfafaa42938f8da6009d9971b968ac))


### Miscellaneous

* **deps:** update astral-sh/setup-uv action to v7 ([#207](https://github.com/barnolacesc/dockyard/issues/207)) ([8b2cfda](https://github.com/barnolacesc/dockyard/commit/8b2cfda4bbfe0afdbcb6f3965e56e0c9de4608eb))

## [0.1.47](https://github.com/barnolacesc/dockyard/compare/v0.1.46...v0.1.47) (2026-03-29)


### Features

* add file-based logging for setup, run, and teardown scripts ([#198](https://github.com/barnolacesc/dockyard/issues/198)) ([949cf67](https://github.com/barnolacesc/dockyard/commit/949cf674bf60aba5b57d01bddf667ef39bd0ef64))
* show changelog in Sparkle update window ([#200](https://github.com/barnolacesc/dockyard/issues/200)) ([3daf92a](https://github.com/barnolacesc/dockyard/commit/3daf92af357e5f69ed804a5f9c388019e21b231b))


### Bug Fixes

* discover CLI tools from user's login shell PATH ([#196](https://github.com/barnolacesc/dockyard/issues/196)) ([b00ae30](https://github.com/barnolacesc/dockyard/commit/b00ae30edefa0939a67767ec039537ebc3fc4ce1))
* suppress incomplete umbrella header warnings from GhosttyKit ([#199](https://github.com/barnolacesc/dockyard/issues/199)) ([9f4ad38](https://github.com/barnolacesc/dockyard/commit/9f4ad38c9e05b842898a8b8bb744c5d9af795336))

## [0.1.46](https://github.com/barnolacesc/dockyard/compare/v0.1.45...v0.1.46) (2026-03-27)


### Bug Fixes

* handle Claude Code versions without --name flag ([#191](https://github.com/barnolacesc/dockyard/issues/191)) ([18d805b](https://github.com/barnolacesc/dockyard/commit/18d805ba3c6b6aaec023b35ac91eb3ae01823f48))


### Miscellaneous

* **deps:** update actions/deploy-pages action to v5 ([#187](https://github.com/barnolacesc/dockyard/issues/187)) ([82fa566](https://github.com/barnolacesc/dockyard/commit/82fa566265dcaa9bb4b21d742f1a58162e46b2fc))

## [0.1.45](https://github.com/barnolacesc/dockyard/compare/v0.1.44...v0.1.45) (2026-03-25)


### Features

* add anonymous usage telemetry via self-hosted Umami ([#186](https://github.com/barnolacesc/dockyard/issues/186)) ([392848c](https://github.com/barnolacesc/dockyard/commit/392848cfa8da966016f01bf7cc502f08ef59671f))
* **website:** embed YouTube demo video in hero section ([#185](https://github.com/barnolacesc/dockyard/issues/185)) ([fb94c51](https://github.com/barnolacesc/dockyard/commit/fb94c511f49dd09fdf1b7e3c25a80b347c1bfada))


### Bug Fixes

* **browser:** handle JavaScript alert, confirm, and prompt dialogs ([#184](https://github.com/barnolacesc/dockyard/issues/184)) ([e4e40bf](https://github.com/barnolacesc/dockyard/commit/e4e40bfaad9ab6347de3dac5050e7b188158ec68))
* cache WKWebView instances to prevent browser tab reload on switch ([#183](https://github.com/barnolacesc/dockyard/issues/183)) ([b6bd587](https://github.com/barnolacesc/dockyard/commit/b6bd587cdb252eb849209af8e9e844449548137a))


### Documentation

* awesome lists submission guide and README install improvements ([#179](https://github.com/barnolacesc/dockyard/issues/179)) ([ae855a1](https://github.com/barnolacesc/dockyard/commit/ae855a1d0c8314aeb10f5039b9672ef0615e7c31))
* replace CLI-centric Get Started with in-app workflow ([#181](https://github.com/barnolacesc/dockyard/issues/181)) ([dd6347d](https://github.com/barnolacesc/dockyard/commit/dd6347d48a125f0d391e8a1d9272c93b26fff327))
* update awesome lists tracking table with submission status ([#182](https://github.com/barnolacesc/dockyard/issues/182)) ([a91bee1](https://github.com/barnolacesc/dockyard/commit/a91bee19e6900cd572bc5da698d454c47908feff))

## [0.1.44](https://github.com/barnolacesc/dockyard/compare/v0.1.43...v0.1.44) (2026-03-24)


### Bug Fixes

* split ProjectSidebar body into computed properties to fix type-check timeout ([#177](https://github.com/barnolacesc/dockyard/issues/177)) ([a48545c](https://github.com/barnolacesc/dockyard/commit/a48545cb22dc02eb6a585b4efb422d8585ca2f10))

## [0.1.43](https://github.com/barnolacesc/dockyard/compare/v0.1.42...v0.1.43) (2026-03-24)


### Bug Fixes

* break up complex ProjectSidebar body to fix release build failure ([#175](https://github.com/barnolacesc/dockyard/issues/175)) ([c49002a](https://github.com/barnolacesc/dockyard/commit/c49002a15646bebb7306db175a5fd0cdf25989c5))

## [0.1.42](https://github.com/barnolacesc/dockyard/compare/v0.1.41...v0.1.42) (2026-03-24)


### Features

* localize NS*UsageDescription privacy strings via InfoPlist.strings ([#173](https://github.com/barnolacesc/dockyard/issues/173)) ([98d4358](https://github.com/barnolacesc/dockyard/commit/98d4358733484b8be59a7a001aa73ce0b206438d)), closes [#172](https://github.com/barnolacesc/dockyard/issues/172)


### Bug Fixes

* add privacy entitlements and TCC usage descriptions for embedded terminal ([#171](https://github.com/barnolacesc/dockyard/issues/171)) ([87c4216](https://github.com/barnolacesc/dockyard/commit/87c4216482fe07fe5c4797ab6ddf4829b8c0995f)), closes [#167](https://github.com/barnolacesc/dockyard/issues/167)
* preserve terminal and browser tabs across workspace navigation ([#168](https://github.com/barnolacesc/dockyard/issues/168)) ([be89532](https://github.com/barnolacesc/dockyard/commit/be89532f3fec4c23715bca40715306c665d5543d))
* sidebar archive button fails due to stale workstream index cache ([#170](https://github.com/barnolacesc/dockyard/issues/170)) ([3727c40](https://github.com/barnolacesc/dockyard/commit/3727c40af9e3db31ce27018abec071ab382337f7))
* use login shell for agent and tmux commands to load user PATH ([#174](https://github.com/barnolacesc/dockyard/issues/174)) ([debcaad](https://github.com/barnolacesc/dockyard/commit/debcaad4bb195ff070fcab0507839592c9826459))

## [0.1.41](https://github.com/barnolacesc/dockyard/compare/v0.1.40...v0.1.41) (2026-03-23)


### Bug Fixes

* rewrite dy-run to exec command directly for ghostty PTY compatibility ([#166](https://github.com/barnolacesc/dockyard/issues/166)) ([90871a9](https://github.com/barnolacesc/dockyard/commit/90871a9f87772ba24ad5400cd8a40e2e74cc9981))
* run build in worktree-create hook for SourceKit resolution ([#163](https://github.com/barnolacesc/dockyard/issues/163)) ([1184e7b](https://github.com/barnolacesc/dockyard/commit/1184e7bd3070ec75df62db098ee4fdc436e7092d)), closes [#161](https://github.com/barnolacesc/dockyard/issues/161)
* skip symlinks when loading doc files in info panel ([#160](https://github.com/barnolacesc/dockyard/issues/160)) ([cd97a42](https://github.com/barnolacesc/dockyard/commit/cd97a42ec950d66da2bc04b5414d4b13d4286e23))
* **website:** link changelog versions to GitHub releases instead of diffs ([#164](https://github.com/barnolacesc/dockyard/issues/164)) ([7f0ccd9](https://github.com/barnolacesc/dockyard/commit/7f0ccd99922f3973943ff18a4ab2c0fa57350a1f))


### CI/CD

* make Ghostty compat test manual-only and arm64-only ([#165](https://github.com/barnolacesc/dockyard/issues/165)) ([2e56331](https://github.com/barnolacesc/dockyard/commit/2e56331d3d5648969a5ce0b8794016f4a76d78a1))

## [0.1.40](https://github.com/barnolacesc/dockyard/compare/v0.1.39...v0.1.40) (2026-03-19)


### Features

* **website:** add llms.txt for AI crawler discovery ([#156](https://github.com/barnolacesc/dockyard/issues/156)) ([1e4fcc2](https://github.com/barnolacesc/dockyard/commit/1e4fcc2d7fb9c3c2f13eaefd113ce0460c7d000e))


### Bug Fixes

* use heap-allocated C strings for ghostty env vars ([#159](https://github.com/barnolacesc/dockyard/issues/159)) ([3c66311](https://github.com/barnolacesc/dockyard/commit/3c6631153e95322e78baa490f5618564fb7889bc))


### Performance

* share SPM package cache across worktrees ([#158](https://github.com/barnolacesc/dockyard/issues/158)) ([e531a5a](https://github.com/barnolacesc/dockyard/commit/e531a5a5aeb5f66db72b8c29141d00d5b4ed80bb))

## [0.1.39](https://github.com/barnolacesc/dockyard/compare/v0.1.38...v0.1.39) (2026-03-19)


### CI/CD

* fix build warnings and improve CI caching ([#154](https://github.com/barnolacesc/dockyard/issues/154)) ([1c2db0b](https://github.com/barnolacesc/dockyard/commit/1c2db0b6d18e5c059aa72b14e705e4df6f88297c))

## [0.1.38](https://github.com/barnolacesc/dockyard/compare/v0.1.37...v0.1.38) (2026-03-19)


### Bug Fixes

* **ci:** prevent premature website deploy during releases ([#145](https://github.com/barnolacesc/dockyard/issues/145)) ([dd2967c](https://github.com/barnolacesc/dockyard/commit/dd2967c4a3b87a0eb225eaf1ae4797c95761e732))
* host appcast on website to avoid Sparkle update race condition ([#149](https://github.com/barnolacesc/dockyard/issues/149)) ([5984c50](https://github.com/barnolacesc/dockyard/commit/5984c5012a7632df4d59e55bad03309cd5070d5a))
* replace blocking runModal calls with async alternatives ([#148](https://github.com/barnolacesc/dockyard/issues/148)) ([a0d7e73](https://github.com/barnolacesc/dockyard/commit/a0d7e734bcf22de1f4a1d81ffc71b16d0457639d))


### Refactoring

* **ci:** embed Sparkle public key in project.yml ([#147](https://github.com/barnolacesc/dockyard/issues/147)) ([6465fb7](https://github.com/barnolacesc/dockyard/commit/6465fb7258e490a1f663432f8938e3b0c3c82278))
* **ci:** embed Sparkle public key in project.yml ([#147](https://github.com/barnolacesc/dockyard/issues/147)) ([f7870fa](https://github.com/barnolacesc/dockyard/commit/f7870fabe94d26be60d52bcb054822743fefbe86))

## [0.1.37](https://github.com/barnolacesc/dockyard/compare/v0.1.36...v0.1.37) (2026-03-19)


### Bug Fixes

* wrap preloaded setup script in login shell ([#143](https://github.com/barnolacesc/dockyard/issues/143)) ([a263d35](https://github.com/barnolacesc/dockyard/commit/a263d35f94a7befdaa19e6922bd88b57ddb5e2a7))

## [0.1.36](https://github.com/barnolacesc/dockyard/compare/v0.1.35...v0.1.36) (2026-03-19)


### Refactoring

* generate Info.plist via XcodeGen and versions.json at deploy time ([#141](https://github.com/barnolacesc/dockyard/issues/141)) ([c1d624b](https://github.com/barnolacesc/dockyard/commit/c1d624b9f5f3192b20213917bdfd33b8c936a153))


### Miscellaneous

* update versions.json to v0.1.35 ([4e0a3ac](https://github.com/barnolacesc/dockyard/commit/4e0a3ac0b8411d4380660ebcce7564ef243df083))

## [0.1.35](https://github.com/barnolacesc/dockyard/compare/v0.1.34...v0.1.35) (2026-03-19)


### Bug Fixes

* correct TmuxSessionTests assertions to match actual output ([#138](https://github.com/barnolacesc/dockyard/issues/138)) ([76dbb87](https://github.com/barnolacesc/dockyard/commit/76dbb87cae1e2dbb6360dbebf35cf810324a8dae)), closes [#137](https://github.com/barnolacesc/dockyard/issues/137)


### Miscellaneous

* update versions.json to v0.1.34 ([4b58179](https://github.com/barnolacesc/dockyard/commit/4b58179dae5c2343039dbe2cc1a907d76df78cdc))

## [0.1.34](https://github.com/barnolacesc/dockyard/compare/v0.1.33...v0.1.34) (2026-03-19)


### Bug Fixes

* run setup/run/teardown scripts in user's login shell ([#135](https://github.com/barnolacesc/dockyard/issues/135)) ([b9d8340](https://github.com/barnolacesc/dockyard/commit/b9d8340a968ccd53859615d7087f869695dc3b2f))


### Miscellaneous

* update versions.json to v0.1.33 ([27ea914](https://github.com/barnolacesc/dockyard/commit/27ea91456cf15ec4d83429e8e0f8e0e15dceb745))

## [0.1.33](https://github.com/barnolacesc/dockyard/compare/v0.1.32...v0.1.33) (2026-03-19)


### Bug Fixes

* **ci:** make dSYM upload non-blocking for releases ([#133](https://github.com/barnolacesc/dockyard/issues/133)) ([e73b829](https://github.com/barnolacesc/dockyard/commit/e73b8299924c5b0a05b6ee0672d7cc2bd1a17a9e))

## [0.1.32](https://github.com/barnolacesc/dockyard/compare/v0.1.31...v0.1.32) (2026-03-19)


### Bug Fixes

* upload dSYMs to Sentry so crash reports are symbolicated ([#131](https://github.com/barnolacesc/dockyard/issues/131)) ([7f4f2b9](https://github.com/barnolacesc/dockyard/commit/7f4f2b9cc80efbd7e0e35b1d62da7b5a50aaf9ff))


### Miscellaneous

* update versions.json to v0.1.31 ([5b0cbbe](https://github.com/barnolacesc/dockyard/commit/5b0cbbea2197b50b8da6d5f020735c825d49a165))

## [0.1.31](https://github.com/barnolacesc/dockyard/compare/v0.1.30...v0.1.31) (2026-03-19)


### Bug Fixes

* align CFBundleVersion with semver so Sparkle detects updates ([#129](https://github.com/barnolacesc/dockyard/issues/129)) ([0bcb0aa](https://github.com/barnolacesc/dockyard/commit/0bcb0aa42c968725bb0efdc76b6f8c0b5b3bf9fd))


### Miscellaneous

* update versions.json to v0.1.30 ([a319936](https://github.com/barnolacesc/dockyard/commit/a31993680a3a5f5ed6abb9b8f2bd7064ccb2a696))

## [0.1.30](https://github.com/barnolacesc/dockyard/compare/v0.1.29...v0.1.30) (2026-03-19)


### Features

* display app version on welcome screen and centralize version access ([#125](https://github.com/barnolacesc/dockyard/issues/125)) ([85d8856](https://github.com/barnolacesc/dockyard/commit/85d8856429c013bd125e94131496b9045eb355c9))
* resolve git worktree paths to main repository when adding projects ([#127](https://github.com/barnolacesc/dockyard/issues/127)) ([780f26d](https://github.com/barnolacesc/dockyard/commit/780f26dafed1dc65aaf5fd4f95bca8ad79fb10fc))


### Miscellaneous

* update versions.json to v0.1.29 ([4649027](https://github.com/barnolacesc/dockyard/commit/4649027154a37bd29fd256193ad8170ddfd800ed))

## [0.1.29](https://github.com/barnolacesc/dockyard/compare/v0.1.28...v0.1.29) (2026-03-18)


### Features

* show port indicator in sidebar and title bar ([#119](https://github.com/barnolacesc/dockyard/issues/119)) ([#123](https://github.com/barnolacesc/dockyard/issues/123)) ([cdb1731](https://github.com/barnolacesc/dockyard/commit/cdb1731c8c7b00a231c081a637a314421e540ff4))


### Bug Fixes

* set run-state files to 0600 and directories to 0700 ([#97](https://github.com/barnolacesc/dockyard/issues/97)) ([#121](https://github.com/barnolacesc/dockyard/issues/121)) ([8009d0d](https://github.com/barnolacesc/dockyard/commit/8009d0db9fe1a479c6a2246450514e37ac3b80c4))
* show spinner when environment pane is restarting ([#89](https://github.com/barnolacesc/dockyard/issues/89)) ([#120](https://github.com/barnolacesc/dockyard/issues/120)) ([7bc3fc3](https://github.com/barnolacesc/dockyard/commit/7bc3fc398e506e88b09062f59a5ba2a810d5cffa))


### Refactoring

* remove legacy JSON file migration code ([#93](https://github.com/barnolacesc/dockyard/issues/93)) ([#122](https://github.com/barnolacesc/dockyard/issues/122)) ([3b5041c](https://github.com/barnolacesc/dockyard/commit/3b5041ca4f6bca93aa09ef722c3544be1904298d))


### Miscellaneous

* update versions.json to v0.1.28 ([1507e37](https://github.com/barnolacesc/dockyard/commit/1507e37d77a4e65753793b8e23abe2215a90bddc))

## [0.1.28](https://github.com/barnolacesc/dockyard/compare/v0.1.27...v0.1.28) (2026-03-18)


### Bug Fixes

* don't double-escape tmux command argument ([#115](https://github.com/barnolacesc/dockyard/issues/115)) ([91aad5e](https://github.com/barnolacesc/dockyard/commit/91aad5eca06148d9739f41438fd5ea19e0ab77a5))


### Miscellaneous

* update versions.json to v0.1.27 ([2daee40](https://github.com/barnolacesc/dockyard/commit/2daee401eed245da006fe552f3ce64b8eecb7842))

## [0.1.27](https://github.com/barnolacesc/dockyard/compare/v0.1.26...v0.1.27) (2026-03-18)


### Bug Fixes

* flatten tmux command to single sh -c level, eliminate nested escaping ([#114](https://github.com/barnolacesc/dockyard/issues/114)) ([c42631f](https://github.com/barnolacesc/dockyard/commit/c42631f113abf10e71498088391b011705b1cbb6))


### Miscellaneous

* update versions.json to v0.1.26 ([0776e67](https://github.com/barnolacesc/dockyard/commit/0776e678857a34597729058bd7b25a49ffced837))


### Documentation

* add hybrid adoption strategy to SwiftGitX analysis ([#112](https://github.com/barnolacesc/dockyard/issues/112)) ([668b3cd](https://github.com/barnolacesc/dockyard/commit/668b3cdae7502609409d795ec692474d85460312))
* add SwiftGitX feasibility analysis ([#110](https://github.com/barnolacesc/dockyard/issues/110)) ([2970473](https://github.com/barnolacesc/dockyard/commit/297047352b56e656ae618829dcfb2463ea3add61))

## [0.1.26](https://github.com/barnolacesc/dockyard/compare/v0.1.25...v0.1.26) (2026-03-18)


### Bug Fixes

* **ci:** add --options=runtime to framework re-signing step ([#108](https://github.com/barnolacesc/dockyard/issues/108)) ([5dcb866](https://github.com/barnolacesc/dockyard/commit/5dcb8668426582d6d0c6bc19d085daafc3666dd5))

## [0.1.25](https://github.com/barnolacesc/dockyard/compare/v0.1.24...v0.1.25) (2026-03-18)


### Bug Fixes

* remove stale baseDirectory argument from MarkdownContentView call ([#106](https://github.com/barnolacesc/dockyard/issues/106)) ([1758aba](https://github.com/barnolacesc/dockyard/commit/1758aba868bd81b884a445f59162f641b0db3e2e))

## [0.1.24](https://github.com/barnolacesc/dockyard/compare/v0.1.23...v0.1.24) (2026-03-18)


### Features

* add Sparkle auto-update ([#39](https://github.com/barnolacesc/dockyard/issues/39)) ([#80](https://github.com/barnolacesc/dockyard/issues/80)) ([83acde7](https://github.com/barnolacesc/dockyard/commit/83acde778dce1d4963c1f06c7f83087ba303ecb1))
* **website:** mobile screenshot layout and modal viewer ([#74](https://github.com/barnolacesc/dockyard/issues/74)) ([#78](https://github.com/barnolacesc/dockyard/issues/78)) ([7cf81e5](https://github.com/barnolacesc/dockyard/commit/7cf81e55ed7729cf7aa9f707861f75b5fda547cb))


### Bug Fixes

* async worktree creation with loading spinner ([#92](https://github.com/barnolacesc/dockyard/issues/92), [#87](https://github.com/barnolacesc/dockyard/issues/87)) ([#101](https://github.com/barnolacesc/dockyard/issues/101)) ([a0d8580](https://github.com/barnolacesc/dockyard/commit/a0d858063b742cb2721dfcbefb3f54d7c66842f1))
* double-quote tmux -e values to handle spaces and special chars ([#94](https://github.com/barnolacesc/dockyard/issues/94)) ([#104](https://github.com/barnolacesc/dockyard/issues/104)) ([a31a676](https://github.com/barnolacesc/dockyard/commit/a31a67668552fa27eba169f3c88a216c466d7b88))
* localize all user-facing strings in alerts and prune UI ([#88](https://github.com/barnolacesc/dockyard/issues/88)) ([#103](https://github.com/barnolacesc/dockyard/issues/103)) ([4fabdb0](https://github.com/barnolacesc/dockyard/commit/4fabdb0c913eb9d6a31f9e1383cd6a6c12cde95c))
* require user consent for dockyard:// URL scheme ([#98](https://github.com/barnolacesc/dockyard/issues/98)) ([#102](https://github.com/barnolacesc/dockyard/issues/102)) ([cfb2e77](https://github.com/barnolacesc/dockyard/commit/cfb2e775d3bdb3385af633317c6876aa7d6adb92))
* strip raw HTML from markdown rendering, remove file:// base URL ([#95](https://github.com/barnolacesc/dockyard/issues/95)) ([#99](https://github.com/barnolacesc/dockyard/issues/99)) ([5c4dce5](https://github.com/barnolacesc/dockyard/commit/5c4dce584ddaddcd8ef0a58e04f0d8ab6e946b1b))


### Refactoring

* move run-state and tmux.conf to ~/Library/Caches/dockyard/ ([#75](https://github.com/barnolacesc/dockyard/issues/75)) ([#76](https://github.com/barnolacesc/dockyard/issues/76)) ([a1de232](https://github.com/barnolacesc/dockyard/commit/a1de232cf57d9eb2754ebcf9c29a1abb05e3149a))


### Miscellaneous

* add prek pre-commit hooks ([#82](https://github.com/barnolacesc/dockyard/issues/82)) ([#83](https://github.com/barnolacesc/dockyard/issues/83)) ([19f08f3](https://github.com/barnolacesc/dockyard/commit/19f08f3218f56b875e0734a53b53a51c735c8637))
* add SwiftFormat hook and update AGENTS.md ([#84](https://github.com/barnolacesc/dockyard/issues/84), [#85](https://github.com/barnolacesc/dockyard/issues/85)) ([#86](https://github.com/barnolacesc/dockyard/issues/86)) ([8656ea8](https://github.com/barnolacesc/dockyard/commit/8656ea81659f318906874885a011c83cb7055841))
* update versions.json to v0.1.23 ([1f0ef5d](https://github.com/barnolacesc/dockyard/commit/1f0ef5d489abaa737bbd1255db2aedb84dce33be))


### Documentation

* add SwiftGit2 feasibility analysis (recommendation: don't adopt) ([#105](https://github.com/barnolacesc/dockyard/issues/105)) ([38fce35](https://github.com/barnolacesc/dockyard/commit/38fce358fc98c59d66e401726e6b2dc69348d47c))
* document ProjectList ObservableObject audit results ([#91](https://github.com/barnolacesc/dockyard/issues/91)) ([#100](https://github.com/barnolacesc/dockyard/issues/100)) ([b38e2b7](https://github.com/barnolacesc/dockyard/commit/b38e2b77b55f42f33822ce4be24f1c84d9a9b70d))

## [0.1.23](https://github.com/barnolacesc/dockyard/compare/v0.1.22...v0.1.23) (2026-03-18)


### Bug Fixes

* migrate project storage from JSON files to UserDefaults ([#70](https://github.com/barnolacesc/dockyard/issues/70)) ([9a86fa5](https://github.com/barnolacesc/dockyard/commit/9a86fa5c14adacbfdaf111b58f31663a27924a59)), closes [#46](https://github.com/barnolacesc/dockyard/issues/46)
* migrate project storage from JSON files to UserDefaults ([#72](https://github.com/barnolacesc/dockyard/issues/72)) ([4a88ebe](https://github.com/barnolacesc/dockyard/commit/4a88ebe497b782bbd02ad4ffd6f1a4195f3f9551)), closes [#46](https://github.com/barnolacesc/dockyard/issues/46)


### Miscellaneous

* update versions.json to v0.1.22 ([51075bb](https://github.com/barnolacesc/dockyard/commit/51075bb96d8fb9430239461201d092385e4e4de5))


### Documentation

* add Sparkle scoping doc; fix(website): native changelog rendering ([#41](https://github.com/barnolacesc/dockyard/issues/41)) ([#73](https://github.com/barnolacesc/dockyard/issues/73)) ([ee9805b](https://github.com/barnolacesc/dockyard/commit/ee9805b6ba1d6400d5ddf45bf76748bcccf5421c))

## [0.1.22](https://github.com/barnolacesc/dockyard/compare/v0.1.21...v0.1.22) (2026-03-18)


### Bug Fixes

* remove double shell-escaping of tmux -e env flags ([#64](https://github.com/barnolacesc/dockyard/issues/64)) ([be08aa4](https://github.com/barnolacesc/dockyard/commit/be08aa45420f6b380dfce87298f866cb47060258))


### Miscellaneous

* update versions.json to v0.1.21 ([db0a820](https://github.com/barnolacesc/dockyard/commit/db0a820ee71fa496a9999e63b851079556862769))

## [0.1.21](https://github.com/barnolacesc/dockyard/compare/v0.1.20...v0.1.21) (2026-03-18)


### Bug Fixes

* **ci:** match local and CI build environments ([#59](https://github.com/barnolacesc/dockyard/issues/59)), add SPM cache path ([#38](https://github.com/barnolacesc/dockyard/issues/38)) ([#60](https://github.com/barnolacesc/dockyard/issues/60)) ([771dc21](https://github.com/barnolacesc/dockyard/commit/771dc2117f98cc16b0b60ea78c232418c1ad7863))
* use ObservableObject for projects to fix Release @State timing ([#43](https://github.com/barnolacesc/dockyard/issues/43)) ([#63](https://github.com/barnolacesc/dockyard/issues/63)) ([c0568c8](https://github.com/barnolacesc/dockyard/commit/c0568c84ccccd8da0761b79b8347921326e4940d))


### Miscellaneous

* update versions.json to v0.1.20 ([88939d1](https://github.com/barnolacesc/dockyard/commit/88939d16b69dd24981be021ea4fc8de3bca76052))


### Documentation

* add release command to build instructions ([#62](https://github.com/barnolacesc/dockyard/issues/62)) ([4ed8099](https://github.com/barnolacesc/dockyard/commit/4ed80997b166a35a9ba80262c2c4b38dc37715d7))

## [0.1.20](https://github.com/barnolacesc/dockyard/compare/v0.1.19...v0.1.20) (2026-03-18)


### Bug Fixes

* use notifications for project/workstream creation ([#43](https://github.com/barnolacesc/dockyard/issues/43)) ([#57](https://github.com/barnolacesc/dockyard/issues/57)) ([75ed058](https://github.com/barnolacesc/dockyard/commit/75ed058599bf263a43af98b5750f9457a1e21f5a))


### Miscellaneous

* update versions.json to v0.1.19 ([0aed24f](https://github.com/barnolacesc/dockyard/commit/0aed24f1b5ff5a656f803d819cdf22b35f988cf8))

## [0.1.19](https://github.com/barnolacesc/dockyard/compare/v0.1.18...v0.1.19) (2026-03-18)


### Bug Fixes

* delay selection after projects mutation to ensure SwiftUI commits ([#43](https://github.com/barnolacesc/dockyard/issues/43)) ([#55](https://github.com/barnolacesc/dockyard/issues/55)) ([ef451ff](https://github.com/barnolacesc/dockyard/commit/ef451ff0536d632744185b48e7b91657f9418714))


### Miscellaneous

* update versions.json to v0.1.18 ([5297fc7](https://github.com/barnolacesc/dockyard/commit/5297fc7a83ef28c566f86a84c898415bfa387899))

## [0.1.18](https://github.com/barnolacesc/dockyard/compare/v0.1.17...v0.1.18) (2026-03-18)


### Bug Fixes

* use atomic callbacks for project and workstream creation ([#43](https://github.com/barnolacesc/dockyard/issues/43)) ([#53](https://github.com/barnolacesc/dockyard/issues/53)) ([080bcb2](https://github.com/barnolacesc/dockyard/commit/080bcb2b9612934b6328aa7432e04d4d32e845c2))


### Miscellaneous

* update versions.json to v0.1.17 ([65042c2](https://github.com/barnolacesc/dockyard/commit/65042c20894d7c95ef70519009ab287f785a4556))

## [0.1.17](https://github.com/barnolacesc/dockyard/compare/v0.1.16...v0.1.17) (2026-03-18)


### Bug Fixes

* **ci:** add actions:write permission for website deploy trigger ([#50](https://github.com/barnolacesc/dockyard/issues/50)) ([272903b](https://github.com/barnolacesc/dockyard/commit/272903b156793a96a8182143fe77adaa6ebef1d9))
* defer workstream selection to let @Binding propagate ([#43](https://github.com/barnolacesc/dockyard/issues/43)) ([#52](https://github.com/barnolacesc/dockyard/issues/52)) ([d687430](https://github.com/barnolacesc/dockyard/commit/d687430d81728eb84fcd2ba224cf2f665ac0721b))


### Miscellaneous

* update versions.json to v0.1.16 ([ff602af](https://github.com/barnolacesc/dockyard/commit/ff602af9f8b7c59e551478d25382429b9e25eed4))

## [0.1.16](https://github.com/barnolacesc/dockyard/compare/v0.1.15...v0.1.16) (2026-03-17)


### Bug Fixes

* use os_log Logger with public privacy for debug logging ([#43](https://github.com/barnolacesc/dockyard/issues/43)) ([#49](https://github.com/barnolacesc/dockyard/issues/49)) ([467d749](https://github.com/barnolacesc/dockyard/commit/467d74982622974bccfe8332e2d8a9b1f96d3859))
* **website:** add brew update to upgrade instructions, trigger deploy after release ([#47](https://github.com/barnolacesc/dockyard/issues/47)) ([385f085](https://github.com/barnolacesc/dockyard/commit/385f085d5f96a711e3feabb456dffbafaa0f088a)), closes [#40](https://github.com/barnolacesc/dockyard/issues/40) [#42](https://github.com/barnolacesc/dockyard/issues/42)


### Miscellaneous

* update versions.json to v0.1.15 ([e898537](https://github.com/barnolacesc/dockyard/commit/e898537e0c959c4f36edb346df47e480cc5f4c05))

## [0.1.15](https://github.com/barnolacesc/dockyard/compare/v0.1.14...v0.1.15) (2026-03-17)


### Bug Fixes

* add comprehensive debug logging for workspace creation ([#43](https://github.com/barnolacesc/dockyard/issues/43)) ([#44](https://github.com/barnolacesc/dockyard/issues/44)) ([9e52aa1](https://github.com/barnolacesc/dockyard/commit/9e52aa1665b7f1da5c7c8a86a2ef091f5df8d749))


### Miscellaneous

* update versions.json to v0.1.14 ([b4c06bc](https://github.com/barnolacesc/dockyard/commit/b4c06bc849f1451a0a5507197d128c1f375ae16a))

## [0.1.14](https://github.com/barnolacesc/dockyard/compare/v0.1.13...v0.1.14) (2026-03-17)


### Bug Fixes

* **ci:** use correct xcodegen-action version tag (1.2.4, no v prefix) ([#36](https://github.com/barnolacesc/dockyard/issues/36)) ([70e79a6](https://github.com/barnolacesc/dockyard/commit/70e79a624e090429cb2e1e97a35ff67421dd76ed))

## [0.1.13](https://github.com/barnolacesc/dockyard/compare/v0.1.12...v0.1.13) (2026-03-17)


### Bug Fixes

* **ci:** use correct xcodegen action (xavierLowmiller/xcodegen-action) ([#34](https://github.com/barnolacesc/dockyard/issues/34)) ([abfcac3](https://github.com/barnolacesc/dockyard/commit/abfcac320332011b7cd50421a2b02e35fc53928c))

## [0.1.12](https://github.com/barnolacesc/dockyard/compare/v0.1.11...v0.1.12) (2026-03-17)


### Bug Fixes

* **ci:** correct xcodegen setup action name ([#32](https://github.com/barnolacesc/dockyard/issues/32)) ([a70ef8a](https://github.com/barnolacesc/dockyard/commit/a70ef8a0af8672665c46a851870e36257ea6d9db))

## [0.1.11](https://github.com/barnolacesc/dockyard/compare/v0.1.10...v0.1.11) (2026-03-17)


### Performance

* **ci:** replace brew with dedicated setup actions for zig and xcodegen ([#30](https://github.com/barnolacesc/dockyard/issues/30)) ([d438aaf](https://github.com/barnolacesc/dockyard/commit/d438aafae5a83a6b5f74c917abe08781f982e3ea))

## [0.1.10](https://github.com/barnolacesc/dockyard/compare/v0.1.9...v0.1.10) (2026-03-17)


### Performance

* **ci:** cache ghostty xcframework between builds ([#26](https://github.com/barnolacesc/dockyard/issues/26)) ([1d51987](https://github.com/barnolacesc/dockyard/commit/1d519873cecf52acf6ffee39c0d47ddd7f52b5a9))
* **ci:** cache SPM packages between builds ([#29](https://github.com/barnolacesc/dockyard/issues/29)) ([960b037](https://github.com/barnolacesc/dockyard/commit/960b03734755023fa4086987a4dfd15031f843a1))


### Miscellaneous

* **deps:** update actions/cache action to v5 ([#27](https://github.com/barnolacesc/dockyard/issues/27)) ([c506297](https://github.com/barnolacesc/dockyard/commit/c50629746d9936178b63399901f82dde0bbb14a2))

## [0.1.9](https://github.com/barnolacesc/dockyard/compare/v0.1.8...v0.1.9) (2026-03-17)


### Bug Fixes

* pass env vars to tmux sessions via -e flags ([#24](https://github.com/barnolacesc/dockyard/issues/24)) ([596f731](https://github.com/barnolacesc/dockyard/commit/596f7313c0a97dfb6ad092b3fb8ea2065d278681))

## [0.1.8](https://github.com/barnolacesc/dockyard/compare/v0.1.7...v0.1.8) (2026-03-17)


### Features

* **website:** add changelog page with timeline layout ([#20](https://github.com/barnolacesc/dockyard/issues/20)) ([d0b38e5](https://github.com/barnolacesc/dockyard/commit/d0b38e50c5043a5da22c8525b6145c5c1e1c1c9a))


### Bug Fixes

* **ci:** remove --deep from app re-signing, add debug logging ([#23](https://github.com/barnolacesc/dockyard/issues/23)) ([d298fb8](https://github.com/barnolacesc/dockyard/commit/d298fb898d6eb081daf244371c0a735208e175c3))
* let release-please bump version in Info.plist ([#22](https://github.com/barnolacesc/dockyard/issues/22)) ([1624a40](https://github.com/barnolacesc/dockyard/commit/1624a40be203c21b3723994b0fe1d3a2d4096fd4))


### Miscellaneous

* update versions.json to v0.1.7 ([7a67bf2](https://github.com/barnolacesc/dockyard/commit/7a67bf2ebb8cea5dc998e788a5c79e17e2f01687))

## [0.1.7](https://github.com/barnolacesc/dockyard/compare/v0.1.6...v0.1.7) (2026-03-17)


### Bug Fixes

* resolve workspace creation failure in production builds ([#18](https://github.com/barnolacesc/dockyard/issues/18)) ([ece00ab](https://github.com/barnolacesc/dockyard/commit/ece00ab0c20b17f4e169c16e1a748804a1ea8222))


### Miscellaneous

* update versions.json to v0.1.6 ([b0acea2](https://github.com/barnolacesc/dockyard/commit/b0acea2441e1fd2dc70ff7035b8b8afa12554fbc))

## [0.1.6](https://github.com/barnolacesc/dockyard/compare/v0.1.5...v0.1.6) (2026-03-17)


### Bug Fixes

* **ci:** enable hardened runtime and secure timestamps for notarization ([#16](https://github.com/barnolacesc/dockyard/issues/16)) ([5f52d57](https://github.com/barnolacesc/dockyard/commit/5f52d576c4ac87d1e88f6a002c291f9322fbafe7))

## [0.1.5](https://github.com/barnolacesc/dockyard/compare/v0.1.4...v0.1.5) (2026-03-17)


### Bug Fixes

* **ci:** fetch Apple notarization log on failure ([#14](https://github.com/barnolacesc/dockyard/issues/14)) ([7fc381e](https://github.com/barnolacesc/dockyard/commit/7fc381ee029486c13ac6e38248396683570c6087))

## [0.1.4](https://github.com/barnolacesc/dockyard/compare/v0.1.3...v0.1.4) (2026-03-17)


### Bug Fixes

* **ci:** skip ghostty app bundle build, only emit xcframework ([#12](https://github.com/barnolacesc/dockyard/issues/12)) ([c5844b3](https://github.com/barnolacesc/dockyard/commit/c5844b3b9203419281d0f61069b2dcb6307b1d9f))

## [0.1.3](https://github.com/barnolacesc/dockyard/compare/v0.1.2...v0.1.3) (2026-03-17)


### Bug Fixes

* **ci:** build ghostty xcframework before release build ([#10](https://github.com/barnolacesc/dockyard/issues/10)) ([f7be824](https://github.com/barnolacesc/dockyard/commit/f7be824119e04304c3a9c46ae84eadbb1f63489d))

## [0.1.2](https://github.com/barnolacesc/dockyard/compare/v0.1.1...v0.1.2) (2026-03-17)


### Bug Fixes

* resolve CI build failure and dy-run notarization ([#8](https://github.com/barnolacesc/dockyard/issues/8)) ([4e74409](https://github.com/barnolacesc/dockyard/commit/4e74409db010682053161d9f1c9bcffe263f1f3b))

## [0.1.1](https://github.com/barnolacesc/dockyard/compare/v0.1.0...v0.1.1) (2026-03-17)


### Features

* add accessibility labels to all interactive elements ([8fc8b9e](https://github.com/barnolacesc/dockyard/commit/8fc8b9e3bc99872af48ab12793082b300fb956b6))
* add copy-branch-name button in workstream info header ([017ea45](https://github.com/barnolacesc/dockyard/commit/017ea451e11b9ece5edb1582655de2d2d1415ba1))
* add doc tabs (README, CLAUDE, AGENTS) to project overview page ([41513e3](https://github.com/barnolacesc/dockyard/commit/41513e3ed1c8915f02acd40ea2f86595407d3138))
* add Environment tab with setup/run script terminals ([da14cfa](https://github.com/barnolacesc/dockyard/commit/da14cfafcb6e1dd2c5d56e965788bea276160490))
* add GitHub Sponsors and Buy Me a Coffee funding options ([3da86a5](https://github.com/barnolacesc/dockyard/commit/3da86a593d36ea92ea9c32e6c211b8181e6651a9))
* add keyboard shortcuts for Rebuild (⌃⇧S) and Start/Rerun (⌃⇧R) ([9d04703](https://github.com/barnolacesc/dockyard/commit/9d047035118f36bd3b435716ea1aa8460c161231))
* add onboarding view with prerequisites and getting started guide ([6b5b09c](https://github.com/barnolacesc/dockyard/commit/6b5b09c12c96dad7219617c557c21ffc673a6254))
* add run-script port detection ([360e453](https://github.com/barnolacesc/dockyard/commit/360e45343c411574bea435565b4027b957458655))
* add scripts/dev.sh for development workflow ([c0be015](https://github.com/barnolacesc/dockyard/commit/c0be0158d4f26c8971d3c642d08e5c4364d4da45))
* add Sentry crash reporting, update privacy policy ([5a2f954](https://github.com/barnolacesc/dockyard/commit/5a2f9547eafb1c6378eb037c54f6bd4a863aa464))
* add setting to disable quit confirmation ([9fb2579](https://github.com/barnolacesc/dockyard/commit/9fb25798b000d57b0bede1f7a591655b7aa8f80b))
* add sponsor message to ff CLI (~1 in 5 runs) ([2cf4428](https://github.com/barnolacesc/dockyard/commit/2cf442824e149e9a98da507f139aeb81524decc4))
* add update checker with sidebar notification badge ([21df890](https://github.com/barnolacesc/dockyard/commit/21df8907d26e08abcf020e8682c09fb5394ecd54))
* automate versions.json update in release workflow ([a5bfb02](https://github.com/barnolacesc/dockyard/commit/a5bfb02d799fc4578cd2f6f7a407b7de394e5a57))
* bundle ff CLI script in app resources ([c03257b](https://github.com/barnolacesc/dockyard/commit/c03257b12d06cd9e090a13184527e90ce1ec713e))
* change workstream navigation to Cmd+Shift+1-9 ([eae8d6a](https://github.com/barnolacesc/dockyard/commit/eae8d6a9d4018bab9206ad9726e1b70086c224c4))
* confirm before quit when workstreams are active ([ab43577](https://github.com/barnolacesc/dockyard/commit/ab435771d8f8c6cd7e48020614e125dab7d8fd1f))
* debug builds use separate identity from release ([23b0d22](https://github.com/barnolacesc/dockyard/commit/23b0d229c1db090af1f7397ba9d07889a76710d5))
* debug icon with orange band, tmux config in .config dir ([cd5d0e7](https://github.com/barnolacesc/dockyard/commit/cd5d0e7cf1e2421cd15bd202aae7ea2029369240))
* notify user when project directories are removed from disk ([e5e6238](https://github.com/barnolacesc/dockyard/commit/e5e6238ad3ea332062127ac6bf5961aa16fa670f))
* preload agent and environment terminals in background on workstream open ([ff8dd2e](https://github.com/barnolacesc/dockyard/commit/ff8dd2ec3598e1dc51adeba012a65a8567656bc7))
* replace MarkdownView with cmark-gfm WKWebView renderer ([3eb7380](https://github.com/barnolacesc/dockyard/commit/3eb7380d6fb2efcea5e8aed921162c7c95f98529))
* restore workspace tab state ([493facb](https://github.com/barnolacesc/dockyard/commit/493facb5ca593dc750b09c4a539615f6ce026ad6))
* separate URL scheme and CLI for debug builds ([ed97fc6](https://github.com/barnolacesc/dockyard/commit/ed97fc668e27371cd64fdf3d5e96b7b1a27a4b83))
* show "Run gh auth login" hint when gh is installed but not authenticated ([a224535](https://github.com/barnolacesc/dockyard/commit/a22453569301df6ceb9c60f9795f3f9f42f66030))
* show install prompt when Claude Code is not found ([49be786](https://github.com/barnolacesc/dockyard/commit/49be7865923e2b047ec9860ebcc90f311ab346ee))
* show page title in browser tab label ([f1f954d](https://github.com/barnolacesc/dockyard/commit/f1f954d65a907c8b3bbc83ce0fb6e12ba88a1dfb))
* show project icon in workstream info header if found ([5ad1966](https://github.com/barnolacesc/dockyard/commit/5ad19666c11ece9b74af9b6a16650904ef55ff71))
* show running command in terminal tab label ([895b6b6](https://github.com/barnolacesc/dockyard/commit/895b6b614971d1d056ea3010447af075a4ac2e20))
* **website:** add favicon, OG image, and SEO meta tags ([eb71e2a](https://github.com/barnolacesc/dockyard/commit/eb71e2ad16457ecd08787f5785d98dcb3c279f6f))
* **website:** add privacy policy page in 4 languages ([6c60735](https://github.com/barnolacesc/dockyard/commit/6c60735e9923a1643a42d6b173d1a8b5ed33a54d))
* **website:** add versions.json and /get page for update notifications ([0e9889d](https://github.com/barnolacesc/dockyard/commit/0e9889ded1a041915a3639527d13d55fbb285148))
* **website:** replace OG image with branded banner ([4c45058](https://github.com/barnolacesc/dockyard/commit/4c4505863760bb9ca277d1d545c4cbdc1ffa437c))
* **website:** replace terminal simulation with real app screenshots ([93cef2f](https://github.com/barnolacesc/dockyard/commit/93cef2f0bfa4a003d440926ce2ec714b8b838ee8))


### Bug Fixes

* add Cmd+E to help view, align Claude install URLs, remove dead code ([ba61ffa](https://github.com/barnolacesc/dockyard/commit/ba61ffa4a0beba8527e9dd4dee3c456782f1f74c))
* add missing localization strings for Settings, HelpView, BrowserView, ProjectOverview ([489a7b8](https://github.com/barnolacesc/dockyard/commit/489a7b83e84cf25d93c58379446de7062373e637))
* address security audit findings ([13e846f](https://github.com/barnolacesc/dockyard/commit/13e846fa54d26ce1cf2e860b7d951b2d75e5b7f0))
* avoid worktree path collision for `/` vs `-` in names ([36ec6d5](https://github.com/barnolacesc/dockyard/commit/36ec6d557222b823eba067883dc12b4742185ecd))
* browser retry hint, dead retryBrowser notification, settings persistence ([0e2e439](https://github.com/barnolacesc/dockyard/commit/0e2e43959c17afbe351d051a834243f5681e3653))
* change workstream shortcuts to Ctrl+1-9 (Cmd+Shift collides with screenshots) ([c90bb91](https://github.com/barnolacesc/dockyard/commit/c90bb916b6ebadcd01766fdcf5a84904a913f998))
* correct embedded terminal selection coordinates ([80a72db](https://github.com/barnolacesc/dockyard/commit/80a72db0c546934a7decb958dd458ced558ec72d))
* disable wait-after-command, fix restart, add favicon sizes ([a0ecbb9](https://github.com/barnolacesc/dockyard/commit/a0ecbb92e0d11e7e8496776bc152dc6de5b60171))
* dispatch surfaceRegistry deinit removal to main thread ([e09edd3](https://github.com/barnolacesc/dockyard/commit/e09edd3d9517dc916d35aefbf46fdca213443999))
* drop redundant .atomic option in FilePersistence ([e95b36b](https://github.com/barnolacesc/dockyard/commit/e95b36baeb2cc6d7512826faae68904b19041c8c))
* eliminate AppleScript command injection in openInTerminal ([82df6f2](https://github.com/barnolacesc/dockyard/commit/82df6f2cc60c082f2c7fb7a8adb57cce1bac3320))
* explicitly free ghostty surface on restart to prevent launch failures ([a489892](https://github.com/barnolacesc/dockyard/commit/a4898929fb76a3d7242450ebc2a85505b1ac8d66))
* hide CLI install when already correctly installed ([1b1c7a1](https://github.com/barnolacesc/dockyard/commit/1b1c7a11a66db5bd4cfafc12fd5e75ca1020368e))
* improve worktree creation error message clarity ([3db0f24](https://github.com/barnolacesc/dockyard/commit/3db0f24ab08456066e470b53f30d75f3e3059549))
* improve worktree creation error message with specific failure reasons ([b85d39a](https://github.com/barnolacesc/dockyard/commit/b85d39a414032c41c51bf86d90516f5029d548d8))
* isolate test config storage from app roster ([e95916c](https://github.com/barnolacesc/dockyard/commit/e95916cfe38a3ae9807ded916c177e24a35f2328))
* localize all remaining hardcoded strings ([a611245](https://github.com/barnolacesc/dockyard/commit/a6112452102e4cc3d4f14237e957e0dfda7b9a14))
* make wait_after_command per-surface, restore agent respawn ([14689b3](https://github.com/barnolacesc/dockyard/commit/14689b30a65342a6fb228e5e2418cf30fbfb2dcb))
* mention all config formats in environment tab instructions ([743ac36](https://github.com/barnolacesc/dockyard/commit/743ac36d205108c4fcc659d00a32e9efe923c6c8))
* move ghostty callbacks out of main actor init ([a0ec131](https://github.com/barnolacesc/dockyard/commit/a0ec1314c65b55fc33c11ad7d0ff9f97631b4889))
* normalize detached HEAD branch name to nil ([339917f](https://github.com/barnolacesc/dockyard/commit/339917fe63328113db508fdf8ad6dc5a123c2921))
* pin third-party CI actions to commit SHAs ([aebdb70](https://github.com/barnolacesc/dockyard/commit/aebdb7080cea6e0edd94a6212d15f880ae7fb32b))
* pretty-print JSON config files for readability ([72092b2](https://github.com/barnolacesc/dockyard/commit/72092b2fbe98cba17df91fa3a84f9d83c66629db))
* prevent env scripts from respawning, add help view links ([6001cec](https://github.com/barnolacesc/dockyard/commit/6001cec83a82f4b7320a85a030c6b82772b28087))
* prevent git flag injection via names starting with dash ([8804fab](https://github.com/barnolacesc/dockyard/commit/8804fab9da62405ca3ddfedf7c9cf5f1c8ca0a79))
* prevent shell injection in TmuxSession.wrapCommand ([b9a26c2](https://github.com/barnolacesc/dockyard/commit/b9a26c25cdee2794e335a662c9bee2bfe3d5418c))
* prevent surfaceRegistry use-after-free and Cmd+W monitor accumulation ([b681cd4](https://github.com/barnolacesc/dockyard/commit/b681cd44fda1078743238c7fde995648139dd749))
* proc_listchildpids returns count not bytes, add Stop button ([70f24b3](https://github.com/barnolacesc/dockyard/commit/70f24b31ff22026aae794292f04b6d6288951d1e))
* propagate errors from FilePersistence.writeAtomically instead of swallowing ([7bbea7f](https://github.com/barnolacesc/dockyard/commit/7bbea7ff5ec2e040bddba426008ca9377d67999d))
* rebuild cached claude command when workstreamName changes ([b0be7e0](https://github.com/barnolacesc/dockyard/commit/b0be7e07d4ba114527ad25ea22aa12d3e18d8d14))
* remove .dockyard/config.json, fix website i18n and nav ([79d9776](https://github.com/barnolacesc/dockyard/commit/79d97760e905ecad4c7facecb656832da5e6102e))
* remove cat workaround, fix env script restart timing ([e98cd5b](https://github.com/barnolacesc/dockyard/commit/e98cd5b7becb56342dee25ef21409947aa6a7b9f))
* remove hard cap on surface cleanup in removeWorkstreamSurfaces ([5ea7ea2](https://github.com/barnolacesc/dockyard/commit/5ea7ea208f50e2b92815ac6dbc138a460bb572ee))
* remove redundant codesign --deep --force on .app bundle ([f44028c](https://github.com/barnolacesc/dockyard/commit/f44028c740655d267e9f6ce354c8817b710e7ebf))
* remove wait_after_command override, let ghostty use its default ([3610a86](https://github.com/barnolacesc/dockyard/commit/3610a86a9af31fc786738ce039d06975e0168310))
* rename "Projects Removed" alert to "Projects Not Found" and use comma-separated list ([0d09a84](https://github.com/barnolacesc/dockyard/commit/0d09a849049dbf247c0523f8e0baf85d27dc1f1b))
* replace favicon PNGs with barnolacesc icons, kill tmux on restart ([af7adc9](https://github.com/barnolacesc/dockyard/commit/af7adc91ebcd42dd5b10b8a9b9262a3e47530c3e))
* replace predictable /tmp filenames with shell variables in CI ([102b3fc](https://github.com/barnolacesc/dockyard/commit/102b3fc9865d3af853a46df59165ffed7e9dd0b1))
* resolve relative image paths in markdown info view ([21807de](https://github.com/barnolacesc/dockyard/commit/21807dedc794b836107f6b74e08f57a887796e08))
* restore keyboard focus rings on browser nav buttons ([e22b4b9](https://github.com/barnolacesc/dockyard/commit/e22b4b9df358a2f2de77cc086dd555d5b31744c2))
* restore native mouse behavior in tmux terminals ([a455855](https://github.com/barnolacesc/dockyard/commit/a4558559fcc13e740f75b0b14becd71e8a90a286))
* restore tmux environment sessions ([d606c1d](https://github.com/barnolacesc/dockyard/commit/d606c1d87f0afdcf692dcc4c5a84692d4605aac0))
* revert CI action SHA pinning to version tags, fix deinit deadlock ([5027aa2](https://github.com/barnolacesc/dockyard/commit/5027aa2615a42273bfac4958d182b169db335284))
* rewrite website translations as native copywriting ([c3af758](https://github.com/barnolacesc/dockyard/commit/c3af7585af24b7303de6ca7f3b40ea0558862d5b))
* scope CI permissions per job for least privilege ([2711fae](https://github.com/barnolacesc/dockyard/commit/2711fae56bc9e510158d4c2dcbdb2f4eec32dd11))
* show alert when adding workstream to non-git directory ([b3356dd](https://github.com/barnolacesc/dockyard/commit/b3356dd53dc8706b1fb43d6921c4ae8b256c7756))
* show error dialog when ghostty fails to initialize ([991214b](https://github.com/barnolacesc/dockyard/commit/991214b6bd9896c43e87e3197c7f923e664217ce))
* show error when worktree creation fails ([1af1cce](https://github.com/barnolacesc/dockyard/commit/1af1cce6e10b39a71c313282294961212079b809))
* show pointer cursor on sidebar bottom buttons ([a185708](https://github.com/barnolacesc/dockyard/commit/a185708fa6762d9fbd0bdf1f241588ec80dadd5c))
* sidebar bottom bar always visible, not clipped by drop zone ([13c057b](https://github.com/barnolacesc/dockyard/commit/13c057b4d63c542116dc100d27242fc6f269347d))
* sign bundled dy-run and stabilize project identity ([aa2d863](https://github.com/barnolacesc/dockyard/commit/aa2d863c34338568d981dbcd5386e90864390a62))
* skip doc tabs for markdown files smaller than 20 bytes ([4e406c6](https://github.com/barnolacesc/dockyard/commit/4e406c695659b3c1972308a3746464ef037d9e8a))
* sleep after env script exits instead of returning to shell ([bb147b2](https://github.com/barnolacesc/dockyard/commit/bb147b2d2e7f434084a912740a645ac2447420d0))
* split tmux/non-tmux env terminal approach, fix rebuild loop ([cc5ee14](https://github.com/barnolacesc/dockyard/commit/cc5ee1482e0cf50fe0490dded9d2c5bf1733a8c8))
* stop swallowing Gatekeeper failures in release script ([7c8b5e5](https://github.com/barnolacesc/dockyard/commit/7c8b5e5c9b247a582b770dafdd23ada50e0c000b))
* surface cleanup now covers all prefixes and generation numbers ([eeb3dba](https://github.com/barnolacesc/dockyard/commit/eeb3dba8dd756125e258e706ff4212c1f42ebf43))
* swap env shortcuts (Rebuild ⌃⇧R, Start/Rerun ⌃⇧S) ([8efc198](https://github.com/barnolacesc/dockyard/commit/8efc198b45fc6a0992aaf448f4c6aa50cf8dbcad))
* translation audit across all 4 languages ([0c8c10c](https://github.com/barnolacesc/dockyard/commit/0c8c10c99f2d8dac0d1cf11a9dcb9f0c46588afd))
* update Buy Me a Coffee URL to barnolacesc account ([856b7fb](https://github.com/barnolacesc/dockyard/commit/856b7fbdeed1428250d5b2ec1a2cb32c9fd05162))
* use cat to keep env terminals open, add Rebuild/Rerun/Start labels ([32286f5](https://github.com/barnolacesc/dockyard/commit/32286f5b0bf12e6b06df4bdb3a8c12f452b6f415))
* use initialInput for all env terminals, fix tmux restart loop ([1e3b3cf](https://github.com/barnolacesc/dockyard/commit/1e3b3cf052e23732bf053c2acddefb4f6581471c))
* use initialInput instead of command for env scripts ([d7c70c9](https://github.com/barnolacesc/dockyard/commit/d7c70c9f47509365e0c3b3552d4430f02019a1dc))
* use keychain profile for CI notarization instead of CLI password ([115050a](https://github.com/barnolacesc/dockyard/commit/115050a70bad4a0de3a1899ffc6789429d6af5f1))
* use smaller font and colon in gh auth login hint ([9dfde67](https://github.com/barnolacesc/dockyard/commit/9dfde67281b786b77e19d8d5609908a5026d40e8))
* validate .env symlink source and fix derivedUUID comment ([4a79d74](https://github.com/barnolacesc/dockyard/commit/4a79d74740743170c7f7522f4cd851742fe9ffe4))
* **website:** add --cask to brew install commands ([efed35e](https://github.com/barnolacesc/dockyard/commit/efed35e39c6a91b550bcc1213d76e0fe43cd6b22))
* **website:** add Claude Code link in features, enable HTML in descriptions ([8cdbdee](https://github.com/barnolacesc/dockyard/commit/8cdbdee832e7682b4f2fb59b9f06cf1404cc4ec5))
* **website:** add Claude Code link in hero text, add tmux to credits ([822e712](https://github.com/barnolacesc/dockyard/commit/822e7129ba1b64801248ca282be2c7f62d02fae5))
* **website:** add copy-to-clipboard visual feedback on /get page ([6fef3b6](https://github.com/barnolacesc/dockyard/commit/6fef3b67315adac0539698338b57efe234d5846d))
* **website:** add upgrade command to /get page ([1da011a](https://github.com/barnolacesc/dockyard/commit/1da011a0eea156bd345aec2a60c1f67fbe175949))
* **website:** adjust skyline spacing (more top margin, less bottom gap) ([77f0a19](https://github.com/barnolacesc/dockyard/commit/77f0a19137190b2883a38c18377ef05ba94feedf))
* **website:** clarify that Claude Code sends code to Anthropic's API ([ae8d649](https://github.com/barnolacesc/dockyard/commit/ae8d64941f43f434b2a7dfbb3900da878e46ceda))
* **website:** compact footer and add sponsor link ([7cc5961](https://github.com/barnolacesc/dockyard/commit/7cc59614717310eda7d00307416aa7a92a592889))
* **website:** fix hreflang x-default, add privacy link, localize sponsor link ([781f0ac](https://github.com/barnolacesc/dockyard/commit/781f0aca05866467b32b7363e4944af5f425b1b4))
* **website:** localize page titles, simplify config section ([e5e673e](https://github.com/barnolacesc/dockyard/commit/e5e673ee772ddf3bb216d38886bcc8d91b461da1))
* **website:** regenerate favicons from hi-res 1024x1024 source ([bab5c34](https://github.com/barnolacesc/dockyard/commit/bab5c34af0a3ab2e291367158d618b88b2c2e1e0))
* **website:** reorder sponsor page, financial support first ([ddd02d1](https://github.com/barnolacesc/dockyard/commit/ddd02d159eb52906646a24c7e7c82d9515fbc0a9))
* **website:** sponsor page sections, ghostty URL, remove duplicate credit ([9966a76](https://github.com/barnolacesc/dockyard/commit/9966a7633da06bb9e6e5c188d000bd4aa81180f7))
* **website:** tighten skyline viewBox to match terminal preview width ([5fb9fb5](https://github.com/barnolacesc/dockyard/commit/5fb9fb5e6f311ee430e7d9e098dcbd5af328932a))
* **website:** translate sponsor page to all 4 languages ([9b906f3](https://github.com/barnolacesc/dockyard/commit/9b906f3352efacc5a1a6c8693b4ac5f75654f641))
* **website:** translate sponsor page to all 4 languages ([2573ebd](https://github.com/barnolacesc/dockyard/commit/2573ebd6f7de4f966070249540825e6819832d89))
* **website:** update built CSS ([f4a0153](https://github.com/barnolacesc/dockyard/commit/f4a015345077c64731d03a7e280b56fd16c276e9))
* **website:** update favicons from barnolacesc.com ([cec8a2d](https://github.com/barnolacesc/dockyard/commit/cec8a2daaa0b5dab400f6c1df0c69733239caa14))
* **website:** update OG image to correct dimensions (1669x630) ([72c3caf](https://github.com/barnolacesc/dockyard/commit/72c3cafc83d8e3dd0da95cc6c9737d4076326693))
* **website:** update OG image to standard 1200x630 dimensions ([e9100dc](https://github.com/barnolacesc/dockyard/commit/e9100dc4da84a89cc824b649a39aa29a3ee026d9))
* **website:** update stylesheet ([4b75d80](https://github.com/barnolacesc/dockyard/commit/4b75d80f53cd00be11379fcb8e57ceac797697f5))
* **website:** use descriptive homepage title for SEO ([77088bb](https://github.com/barnolacesc/dockyard/commit/77088bbe9c138eea72466536a9d07f7631c6cd27))
* **website:** use proper hero title for CA/ES ([e8e3ea5](https://github.com/barnolacesc/dockyard/commit/e8e3ea5511fcd1ed36e56d0481b68c5edc9f2cbd))


### Refactoring

* consolidate duplicated performArchive into shared function ([68b6885](https://github.com/barnolacesc/dockyard/commit/68b6885e0636e4ae88a375cfd93779816e180fd2))
* extract abbreviatePath into shared String extension ([5dcf9a4](https://github.com/barnolacesc/dockyard/commit/5dcf9a47329e73e7b48abb61d1cd7df8ce743d4e))
* move derivedUUID to PathUtilities ([7035f33](https://github.com/barnolacesc/dockyard/commit/7035f33fbeb423056d106b80c3520faf9830e444))
* move persistence from UserDefaults to JSON files ([d79a80b](https://github.com/barnolacesc/dockyard/commit/d79a80b8209104ad0603eb946fd09adec9653f51))
* move retroactive Identifiable conformances to PathUtilities ([12f47a7](https://github.com/barnolacesc/dockyard/commit/12f47a7c953bfa44bf6c9560192def1c1e74d445))
* remove dead code and misleading async ([089ab29](https://github.com/barnolacesc/dockyard/commit/089ab29fe41032ee2ef1d1e87e27f1b50f1ca2a3))
* remove emdash/conductor/superset config compatibility ([ddcb924](https://github.com/barnolacesc/dockyard/commit/ddcb92473b291b45acd546de73cf588cf4baaa74))
* remove emdash/conductor/superset, make run script on-demand ([c2272c7](https://github.com/barnolacesc/dockyard/commit/c2272c728c49de45b6d3ee3faaf923e6033940f3))
* remove redundant objectWillChange handler for cachedClaudeCommand ([6a41461](https://github.com/barnolacesc/dockyard/commit/6a41461c69deebfa1460610f97b2799557e4dc24))
* rename bridging header, pin ghostty v1.3.1, modernize project ([c78270c](https://github.com/barnolacesc/dockyard/commit/c78270c70474277259a64284d2da599311dd35a1))
* **website:** remove dead HTML content from homepage ([5e8f015](https://github.com/barnolacesc/dockyard/commit/5e8f0153d9fb7c71535c56fe4720d49dfbc8200f))


### Performance

* cache projectIndex/workstreamIndex in ProjectSidebar ([b275ffa](https://github.com/barnolacesc/dockyard/commit/b275ffac0178bc607546a61adb501b3f3e600675))
* consolidate polling timers ([4e816e1](https://github.com/barnolacesc/dockyard/commit/4e816e19fd90f065afdf6b192f1a724e689d816c))
* occlude non-visible terminal surfaces to save GPU ([e1cf600](https://github.com/barnolacesc/dockyard/commit/e1cf60063abc2460fb8d80c013283b663a899da4))
* parallelize git subprocess calls in refreshPathValidity ([63671ba](https://github.com/barnolacesc/dockyard/commit/63671ba3c89c8550db901ab9f015ebb8898a9ed4))


### Miscellaneous

* add OG banner design to future TODO ([07fea3c](https://github.com/barnolacesc/dockyard/commit/07fea3cdcd61b11ec3f7c6131fd0c039d5bfabba))
* clean up TODO list ([7caf9ad](https://github.com/barnolacesc/dockyard/commit/7caf9ada4f65d89159e2c05f61d3a1d1cf76d052))
* clean up TODO, deduplicate, record terminal lifecycle fixes ([c1ab179](https://github.com/barnolacesc/dockyard/commit/c1ab17979581712a1d43609b2098497642b815d8))
* consolidate TODO list, mark completed items ([ff0a2b2](https://github.com/barnolacesc/dockyard/commit/ff0a2b2d0af772a12fec29f09c72fcf1b5da8aeb))
* **deps:** update actions/checkout action to v6 ([#6](https://github.com/barnolacesc/dockyard/issues/6)) ([c9ea157](https://github.com/barnolacesc/dockyard/commit/c9ea157442af9f42b5b5238bfb20270fb3ca56e6))
* **deps:** update dependency macos to v15 ([#7](https://github.com/barnolacesc/dockyard/issues/7)) ([67754f9](https://github.com/barnolacesc/dockyard/commit/67754f9ebb5fa2072977bd68f24f80c3d7416866))
* enable strict concurrency checks ([4b95cbe](https://github.com/barnolacesc/dockyard/commit/4b95cbeafe9308a7321475e697b0ef577cfe1945))
* flip project to swift 6 ([bf0c227](https://github.com/barnolacesc/dockyard/commit/bf0c227347349f7386310a65e22182f4ba546080))
* increase CLI sponsor message frequency to 1 in 2 runs ([9740718](https://github.com/barnolacesc/dockyard/commit/97407182ca13ed419c0678c8d6bbb361807e314a))
* mark CI scoping, onboarding, and persistence migration as done ([5923068](https://github.com/barnolacesc/dockyard/commit/5923068ab32f61d96c724ae998a2d6007b96d05a))
* mark completed items in TODO ([e3fbc45](https://github.com/barnolacesc/dockyard/commit/e3fbc4525ec79137c272c8b204d192c78b48c5a6))
* mark completed TODO items from latest parallel batch ([e467b93](https://github.com/barnolacesc/dockyard/commit/e467b936b1fe437fd6bf44f02ef7714b560b3d4a))
* mark completed TODO items from parallel agent work ([689a334](https://github.com/barnolacesc/dockyard/commit/689a334bfe950bd28bfa02124c193b96a68f6786))
* mark Homebrew tap as done in TODO ([a10ff74](https://github.com/barnolacesc/dockyard/commit/a10ff74b57924e693155bc4ae926983e1a8b45c1))
* mark port detection as implemented, update TODO ([7f530be](https://github.com/barnolacesc/dockyard/commit/7f530befd7a6d0f9b7051ca249c3a8e5932fc73e))
* mark projectIndex caching as done ([b911cb7](https://github.com/barnolacesc/dockyard/commit/b911cb72088f84e29aa29c6316ce8abd95af8cb1))
* mark round 2 fixes done, add release routine documentation task ([9b6457e](https://github.com/barnolacesc/dockyard/commit/9b6457e64e9752c77fc0ed2ce38c58e81bf9d7bd))
* mark round 2/3 UX and website fixes as done ([2435d54](https://github.com/barnolacesc/dockyard/commit/2435d549c158a96329b7fdf470dddf7c4acbc365))
* move distribution and release docs to pre-release ([6658477](https://github.com/barnolacesc/dockyard/commit/66584772bbaf469c8de57ada890e038f8c805789))
* remove node_modules from repo, add to .gitignore ([6753168](https://github.com/barnolacesc/dockyard/commit/675316869598b330bc80488216aaf4559146914e))
* triage TODO for pre-release push ([eda0c40](https://github.com/barnolacesc/dockyard/commit/eda0c40d78bc885e851e93f825ec94fce99902f2))
* update style ([3b1b9fa](https://github.com/barnolacesc/dockyard/commit/3b1b9fad00b42a913ee50449d41f28ff9eaa8a42))
* update todo ([77bbdcf](https://github.com/barnolacesc/dockyard/commit/77bbdcfba75da3db14cf07b78cbd7dc1082a71e6))
* update TODO with round 2 fixes and new planning tasks ([94514db](https://github.com/barnolacesc/dockyard/commit/94514db959f149b463d858e0a292d5605710e1e8))
* update TODO, remove stale config.json reference ([805e3f1](https://github.com/barnolacesc/dockyard/commit/805e3f12cbcec6ce1a62731682750e64bdc8b60a))


### Documentation

* add CONTRIBUTING.md and CODE_OF_CONDUCT.md ([ae5694f](https://github.com/barnolacesc/dockyard/commit/ae5694f234fac7d67e99db801e76279fc69e5580))
* add credits section to README and update TODO ([24aa040](https://github.com/barnolacesc/dockyard/commit/24aa040102afe5425b9198a0579c8108041e4ffd))
* add distribution and auto-update strategy ([1e33fdf](https://github.com/barnolacesc/dockyard/commit/1e33fdf8e37b27f18335482784fd1f1a36977243))
* add remaining audit findings to TODO ([e8381bb](https://github.com/barnolacesc/dockyard/commit/e8381bbc06527a105ea8163672e40603698f3f6e))
* add round 2 audit findings to TODO ([7e5d8e2](https://github.com/barnolacesc/dockyard/commit/7e5d8e2ec1885c366049f1dd4f7522011ef44757))
* add slow background polling fallback for port detection ([37a9cec](https://github.com/barnolacesc/dockyard/commit/37a9cecd5d1f3151e4c18b3270f7152444516bd9))
* add support section to README ([f75de3d](https://github.com/barnolacesc/dockyard/commit/f75de3d2e05bd73c870a3b58f97cc2be3202567d))
* add Swift 6 strict concurrency migration plan ([97193fd](https://github.com/barnolacesc/dockyard/commit/97193fdb753a26e036bc16e60b4b714e69d922b0))
* clarify dy-run crash recovery (user hits Rerun, no special handling) ([78cffae](https://github.com/barnolacesc/dockyard/commit/78cffae2aaa014bb8a24a80003368754f3e4f204))
* comprehensive TODO from security and architecture audit ([a2032da](https://github.com/barnolacesc/dockyard/commit/a2032da665e541c3a5f44915c9fcb53c3820b2fd))
* comprehensive TODO rewrite, add missing items ([275f839](https://github.com/barnolacesc/dockyard/commit/275f839ba0b0f40080f1b170843953cd994828b1))
* consolidate distribution docs ([9678046](https://github.com/barnolacesc/dockyard/commit/9678046f447707208eb68fabd3ab7a3f870ce7ed))
* consolidate port detection into final implementation plan ([3f351c4](https://github.com/barnolacesc/dockyard/commit/3f351c4e3db96b9db755e7d8f16182a7687cec21))
* fix README install/upgrade instructions, update CLAUDE.md ([8286c99](https://github.com/barnolacesc/dockyard/commit/8286c9939536cdab3a3bea1743c4fe1545c3d493))
* recommend public_repo scope for HOMEBREW_TAP_TOKEN ([36fc5c5](https://github.com/barnolacesc/dockyard/commit/36fc5c5bac32f68f17ef15dfee6d7f832fa6f1cb))
* remove port detection disable setting question (not needed) ([3f1757b](https://github.com/barnolacesc/dockyard/commit/3f1757b686ed01197ab119d378b6614afc075ad6))
* rename CLAUDE.md to AGENTS.md, update README and TODO ([26dd2ad](https://github.com/barnolacesc/dockyard/commit/26dd2ad9de8591ad91cbb15b92c2eb291d37c6f6))
* scope crash reporting options and implementation plan ([e19d437](https://github.com/barnolacesc/dockyard/commit/e19d437d7204e55bc018cca41220c5f1d5900d09))
* scope port detection for run scripts ([bd49c43](https://github.com/barnolacesc/dockyard/commit/bd49c433db94049a72cbffc4530f053e8814ae78))
* update distribution.md with current CI workflow and release routine ([a7bb738](https://github.com/barnolacesc/dockyard/commit/a7bb73808c8c8b9d92e9645169d8c7b2c7d2a536))
* update README, AGENTS.md, website, TODO for port detection ([5e63d17](https://github.com/barnolacesc/dockyard/commit/5e63d171bb3a66ce52c984be168aebe98550b7b9))
* update shortcuts in README and CLAUDE.md ([c92817e](https://github.com/barnolacesc/dockyard/commit/c92817e2f17ac225ae4ffaeca52b11101f74aa64))
* use FSEvents instead of polling for port detection state ([2510b6f](https://github.com/barnolacesc/dockyard/commit/2510b6f3222b016917b1a471ab858aef75c50ef9))


### CI/CD

* add weekly Ghostty compatibility test workflow ([6ab12f6](https://github.com/barnolacesc/dockyard/commit/6ab12f68354bd681ced75408ace18cfde03672cd))
* automate build, sign, notarize, DMG, and release upload ([ac60ae1](https://github.com/barnolacesc/dockyard/commit/ac60ae152066eb1d71bc8625f3cd16296accaabc))
