# VibeDeck

Transforma um Android parado em um deck de teclas para o Mac.

- `mac/`: editor e servidor (SwiftUI). Guarda a configuração e executa as ações.
- `android/`: o deck (Kotlin, Compose, Android 8+). Só mostra as teclas e avisa o Mac qual foi tocada.

## Usar

1. Compile (veja abaixo), abra `dist/VibeDeck.app` e clique em **Conectar celular**.
2. Sem o app no Android, clique em **Instalar** e leia o QR code. Depois disso, versões novas chegam pela própria conexão.
3. No celular, toque no nome do Mac, compare o código de 6 dígitos e confirme **nos dois** aparelhos.
4. Atalhos de teclado, digitar texto, captura e bloqueio precisam de **Privacidade e Segurança → Acessibilidade**.

Perfis prontos: **Novo perfil → Zoom** (atalhos padrão do Zoom) e **OBS** (conexão direta; ligue o servidor WebSocket em Ferramentas).

## Personalizar

- **Faixa digital** (por perfil): infos ao vivo sobre luz, animação ou vídeo/GIF. Arraste a divisória na prévia ou use o controle para dividir a tela entre faixa (12% a 80%) e botões; a faixa pode ficar em cima, embaixo ou nas laterais.
- **Coleção de faixas:** 14 prontas, por app e por função, em `Strips.swift`. A faixa segue o app em uso ou o deslizar no celular; tamanho e posição ficam no perfil. *Tocando agora* lê o Spotify ou o Música e busca a capa nos servidores do Spotify.
- **Posição do celular:** deitado, em pé ou girando junto. Vale para todos os perfis e mantém a ordem das teclas.
- **Medidores:** CPU, memória, GPU, temperatura, bateria e espaço em disco. A temperatura usa sensores sem API pública do macOS; se uma versão futura os retirar, a tecla mostra um traço.
- **Luzes seguem a vibe**, **Ícones grandes** e **Formato das teclas** ficam nas opções do perfil.
- Vídeos são convertidos no Mac (540p, sem som, até 30 s) e guardados em `media/`, ao lado de `deck.json`.

## Compilar

`./scripts/build.sh` gera `dist/VibeDeck.app` e `dist/VibeDeck.apk`. Precisa de macOS 14+, Xcode com Swift 6.2, JDK 17+, Gradle 9.1+ e Android SDK 36 (`ANDROID_HOME`). Se existir, `~/.vibedeck-toolchain/env.sh` é carregado antes.

Para o celular receber uma versão nova, aumente `versionCode` em `android/app/build.gradle.kts`.

Crie a sua chave em `android/signing/vibedeck.keystore` (alias `androiddebugkey`, senha `android`); sem ela, vale a chave de depuração da sua máquina. Ela assina o APK e fica fora do git. **Guarde uma cópia privada:** sem ela, o Android recusa atualizações e é preciso reinstalar. Quem a tiver pode assinar uma versão falsa.

Testes: `swift test --package-path mac` e `gradle -p android :app:testDebugUnitTest`.

## Segurança

- WebSocket na porta 48620, anunciado por Bonjour, só para endereços da rede local. O APK sai pela 48621 apenas depois de clicar em Instalar, num endereço sorteado.
- Cada conexão usa chaves descartáveis (ECDH P-256) e AES-256-GCM. Gravar o tráfego e roubar o segredo depois não abre a conversa.
- Mac e celular provam conhecer o segredo do pareamento; a prova vale só para aquela conexão.
- Pareamento só com a janela aberta e código conferido nos dois lados. Expira após 30 dias sem uso.
- Segredos no Keychain (Mac) e no Android Keystore (celular).
- O celular envia apenas o id da tecla, nunca um comando. Com o Mac bloqueado, só som e controles do próprio deck funcionam.
- Limites conhecidos: o nome do Mac aparece na rede, o primeiro download do APK não é cifrado, e o protocolo não passou por auditoria externa.

O protocolo está descrito em `Crypto.swift`, espelhado em `Crypto.kt` e `Link.kt`. Os testes usam os mesmos vetores dos dois lados.

Configuração: `~/Library/Application Support/VibeDeck/`.
