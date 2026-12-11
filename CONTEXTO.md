# CONTEXTO: onde o projeto está e como retomar

Escrito em 2026-12-11 a partir do `CLAUDE.md`, de `docs/TAIKO_STATUS.md`, de `docs/TEXTURE_UPSCALE.md`, do `git log` e do
histórico das sessões de trabalho. O que não consegui confirmar está marcado como **não verificado**.

A pasta `taikorecomp` completa (arquivos do jogo extraídos pelo próprio jogador, texturas geradas, análises, o
repositório e os builds) fica em `D:\projetos\taikorecomp`. Este repositório é a subpasta `TaikoRecomp-new`; a pasta com
`exefs` e `romfs` do jogo está em `D:\projetos\taikorecomp\dump-console\taikodnf`.

## Objetivo

Recompilação estática para PC de *Taiko no Tatsujin: Drum 'n' Fun!* (Switch), a partir dos arquivos do jogo extraídos
pelo próprio jogador.
Fork do LAS Recomp (MIT), branch `taiko`, base `beta_6`. Alvo aceito: build ID `138A063437CB14AB...` (o instalador do
pacote recusa outro).

Metas pela ordem em que o usuário as definiu:
1. Primeira versão jogável.
2. **120 Hz nativos de verdade**: lógica, julgamento das notas, rolagem e animações atualizando 120 vezes por segundo.
3. Upscale de texturas como o Waddamburo faz (feito, ver abaixo).

**Regra fixa do usuário** (`CLAUDE.md`): nenhuma técnica que gere, interpole, extrapole ou duplique quadros (frame
generation, interpolação entre estados, reprojeção, dobrar quadros, motion smoothing). Avaliar animação feita pelos
artistas em tempo fracionário é permitido. O `-Smooth` de `play_taiko.ps1` (extrapolação) existe desde o início e **vai
contra essa regra para o objetivo de 120 Hz**; não usar como solução.

## Estado atual

**Funciona** (medido, com evidências no `CLAUDE.md` e em `docs/TAIKO_STATUS.md`):
- Lift de `main` e `sdk` sem instruções não suportadas; boot, Vulkan, áudio (incluindo o decodificador Opus `hwopus`),
  modo Taiko, Party Games, resultados, 60 e 120 fps estáveis.
- 120 Hz nativo: o relógio dos minigames, as esperas contadas em atualizações e outras contagens por quadro foram
  corrigidos (`tools/patches_taiko.py`). Comparação 60 contra 120 Hz de Taiko Mode, intro e 8 Party Games: nenhum correu
  mais rápido a 120 Hz.
- Travamento no boot: o **sintoma** foi resolvido (leitores de HID substituídos em `runtime/taiko/hid_motion.c`: 40 de 40
  boots sem travar). A **causa** (mapas de memória sobrepostos) só ficou mais rara: a região de alias de 32 GB, hoje
  padrão, baixou as sobreposições de 15 em 30 boots para 2 em 30 (e 5 em 60 numa segunda medição); não zerou.
- Crash no fim da tela de resultados de minigame: resolvido (o alocador do jogo ficava sem endereços na região de alias de
  4 GB; com 32 GB não reproduz).
- Travamentos ao apertar + ou - na seleção de modo, ao abrir o seletor de usuário e a tela de pareamento de controle:
  resolvidos em `runtime/taiko/applets.c`. Online Battle e Local Wireless não derrubam mais (`runtime/taiko/network.c`).
- Upscale de texturas (Real-ESRGAN `realesr-animevideov3` x3 na GPU, cache em `%LOCALAPPDATA%\TaikoRecomp\textures`),
  testado a 120 Hz: `scripts\play_taiko_hd.ps1`, detalhes em `docs/TEXTURE_UPSCALE.md`.
- Pacote para outras pessoas: `scripts\make_taiko_dist.ps1` gera `build\dist\TaikoRecomp-<data>.zip` (sem arquivos do
  jogo; `Jogar-60Hz.exe` e `Jogar-120Hz.exe` compilam a biblioteca do jogo na primeira execução).

**Pendente ou não verificado:**
- O teste mais importante: jogar a 120 Hz **com som e janela visível**, pelo `Jogar-120Hz.exe` do pacote. Tudo o que foi
  medido até aqui rodou com janela escondida, mudo ou com scripts de entrada.
- Calibração por vibração (RumCal) exige dois Joy-Cons com HD rumble, que o runtime não emula; o patch opcional de
  calibração a 120 Hz (`LARECOMP_TAIKO_CALIB=1`) está **sem teste** e desligado.
- Minigames bloqueados ("????????") só podem ser testados depois de liberados.
- Sem emulação do sensor de seis eixos (modo de balançar o Joy-Con); só botões.
- Latência de entrada e de áudio: plano escrito em `docs/TAIKO_STATUS.md`, **não iniciado**.
- Causa exata de pequenas variações de som no Daruma Knockdown entre 60 e 120 Hz: desconhecida (adversários do
  computador variam).

## Onde parei e próximos passos

Pausei a pedido do usuário (2026-11-28 a 2026-12-09), até os outros ports de referência (`refs`) evoluírem. Estado do
git: branch `taiko`, tudo commitado, 60 commits à frente do `upstream/beta_6` (enviados ao fork no GitHub no dia
2026-12-11). Próximos passos concretos:
1. Teste visível a 120 Hz com som, e ajustar o que o usuário notar.
2. Se houver dois Joy-Cons: testar a calibração e decidir se o patch de calibração vira padrão.
3. Atacar a latência (medir botão, `GetNpadState`, som de acerto, quadro na tela, antes de mexer).
4. Quando os projetos de referência trouxerem algo útil (lista em `docs/REFERENCES.md`), comparar com o nosso.

## Como compilar e rodar

Requisitos: MSYS2 em `C:\msys64` (UCRT64: clang, lld, make, SDL3, FFmpeg, Vulkan, shaderc), Python 3.12 com venv em
`tools\venv` (unicorn, capstone, lz4). Preparação: `powershell -ExecutionPolicy Bypass -File tools\setup_windows.ps1`
(`docs/BUILD-windows.md`). Clonar com LF (`core.autocrlf=false`).

```powershell
# a partir da raiz do repositório; <exefs> = pasta exefs do dump
tools\venv\Scripts\python.exe tools\gen.py sdk  <exefs>\sdk  0x7008000000 generated\sdk --hle runtime\hle\hle_symbols.txt --simd c --game taiko
tools\venv\Scripts\python.exe tools\gen.py main <exefs>\main 0x7000000000 generated\main --simd c --game taiko
# num shell UCRT64 (ou Git Bash com C:\msys64\ucrt64\bin primeiro no PATH):
make GAME=taiko -j build/lasrecomp.exe build/lasgame.dll
.\play_taiko.ps1 -Game <pasta com exefs e romfs>      # log em taiko.log
```

`play_taiko.ps1` traz no parâmetro `-Game` um caminho padrão antigo (na pasta `taikorecomp` do perfil do usuário no C:);
depois de mover a pasta, passe `-Game D:\projetos\taikorecomp\dump-console\taikodnf`.

## O que NÃO está no repositório

Só em `D:\projetos\taikorecomp`, e tudo vem do jogo do próprio usuário (nunca versionar, regra do `AGENTS.md`):
- `dump-console\taikodnf` (pastas `exefs`, `romfs` e de conteúdo adicional), o arquivo compactado dela, `game-dump` e
  `dump-console\taikoadventure`.
- `generated\` (código C gerado, regenerável com `gen.py`), `build\`, `build\dist\TaikoRecomp-20261128.zip`.
- Texturas extraídas em tempo de execução e as upscaladas (`texdump`, `texup`, `texup_bicubic`, `texup_subset`): arte do jogo.
- `venv-upscale` e o modelo do upscaler (`setup` do `play_taiko_hd.ps1` refaz).
- `analise-adventure` (análise do Rhythmic Adventure Pack; o código desse port está no repositório `taikoportrecomp`).
