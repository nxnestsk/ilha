<img src="assets/icone.png" alt="Ícone da Ilha: uma ilha com uma palmeira" width="96">

# Ilha

![Swift 6](https://img.shields.io/badge/swift-6-orange)
![macOS 14.2+](https://img.shields.io/badge/macOS-14.2%2B-blue)
![Sem dependências](https://img.shields.io/badge/depend%C3%AAncias-nenhuma-green)

O notch do Mac transformado num pequeno centro de atividades, com um modo **Foco** que escolhe a música para trabalhar ou estudar.

<img src="assets/musica.png" alt="Separador da música" width="660">

Ao expandir, a capa ocupa o ecrã todo:

<img src="assets/ecra-inteiro.png" alt="Capa do álbum em ecrã inteiro, com os controlos" width="660">

## Porque existe

Começou como uma alternativa pessoal a apps de notch como a Sapphire: algo que eu pudesse usar e mudar à minha vontade, sem pagar e a perceber o que faz. A inspiração é a ideia; o código e o desenho são próprios.

Depois ganhou uma função que queria mesmo: quando me sento a **trabalhar ou estudar**, carrego num botão e começa a tocar um álbum do meu gosto, sem perder tempo a escolher. Os álbuns já ouvidos ficam marcados, e um **histórico** mostra o que ouvi em cada dia.

## Bateria dos fones

Com o som a sair por fones Bluetooth que informem a bateria, a Ilha mostra-a no topo, junto à hora. Com várias peças, vale a mais fraca.

## Foco

<img src="assets/foco.png" alt="Lista de álbuns no Foco" width="660">

- Por omissão, o foco dura o **álbum** que está a tocar (a pausa no Spotify não conta) e recomeça com o álbum seguinte. A duração é lida da página de incorporação do álbum no Spotify.
- Blocos de **25 + 5** ou **50 + 10** minutos, ou sem limite: a música pára na pausa e volta sozinha. **Terminar** acaba a sessão.
- Nos blocos, se puseres o Spotify em pausa durante o foco, a contagem também pára.
- Atalho **⌃⌥F** para começar com um álbum ao acaso, ou para terminar.
- Duas listas, **Trabalhar** e **Estudar**, com os álbuns que tu escolhes.
- Junta um álbum copiando o link no Spotify e carregando em **Colar álbum**.
- Escolhe pela capa ou carrega em **Sortear**.
- Só repete depois de todos terem tocado, e passa sozinha ao seguinte quando um acaba.

Não precisa de conta de programador, chaves nem palavras-passe.

## Histórico

<img src="assets/historico.png" alt="Histórico com calendário e álbuns mais ouvidos" width="660">

Horas de foco por dia e por mês, meta semanal, calendário com as capas de cada dia, os mais ouvidos, linha do tempo, filtros e pesquisa. Regista o tempo das sessões de foco e os álbuns postos a tocar pelo Foco.

*As capturas usam álbuns inventados.*

## Resto das funcionalidades

- Música do Spotify ou da app Música, com capa, controlos e volume do leitor
- **Widget na secretária** com a capa em grande, o fundo nas cores do álbum e os controlos; arrasta-se pelo fundo e liga-se no menu da barra
- **Capa em ecrã inteiro**, a partir do separador da música, do widget ou do menu; sai com **Esc**
- Prateleira de ficheiros e zona de **AirDrop**: larga lá os ficheiros para os enviar logo
- Temporizador, calendário e meteorologia
- Dividir o ecrã: arrasta uma janela para o topo, escolhe a zona (metades, terços, 2/3 + 1/3, quartos ou ecrã todo) e larga. **Esc** cancela
- Manter o Mac acordado, pausa para os olhos e aviso de ligações Bluetooth
- A cor de destaque combina com a capa do álbum que está a tocar

## Instalação

Precisa das ferramentas de linha de comandos da Apple. Não é preciso o Xcode.

```bash
xcode-select --install   # só se ainda não as tiveres
git clone https://github.com/nxnestsk/ilha.git
cd ilha
./build.sh
cp -R Ilha.app /Applications/
open /Applications/Ilha.app
```

Passa o rato no notch para abrir. Na barra de menus, o ícone da palmeira permite escolher a cidade, ligar a pausa para os olhos, abrir ao iniciar sessão e sair.

## Segurança e privacidade

### Permissões

O macOS pede cada uma quando é precisa. Podes recusar e o resto continua a funcionar.

| Permissão | Para quê |
|---|---|
| Automação | Ler e controlar o Spotify e a app Música |
| Acessibilidade | Mover a janela ativa. É uma permissão poderosa: só a dês se usares as zonas |
| Calendário | Mostrar os próximos eventos |
| Bluetooth | Avisar quando um dispositivo se liga |

### O que sai do teu Mac

| Destino | O que é enviado | Quando |
|---|---|---|
| Spotify (`open.spotify.com` e o servidor das capas) | Identificador do álbum e pedidos das capas | Ao juntar álbuns e ao mostrar capas |
| Open-Meteo | A cidade que escolheres e as suas coordenadas | Só se escolheres uma cidade |

Não há contas, estatísticas de utilização nem servidores próprios.

### O que fica guardado

As listas, o histórico e o tempo de foco ficam em `~/Library/Application Support/Ilha/`, em JSON sem cifra. As preferências ficam no sistema.

### Nota sobre a assinatura

A app é compilada no teu Mac e assinada localmente, sem certificado da Apple nem revisão por terceiros. O código é curto: lê-o antes de dar permissões. Com a assinatura anónima, o macOS volta a pedir as permissões depois de cada compilação. Para as manter, cria no Acesso a Porta-chaves um certificado de assinatura de código chamado `Assinatura local (Comuta e Ilha)`; o `build.sh` usa-o se existir.

## Estrutura

```
Sources/App.swift        janela do notch, menu e arranque
Sources/Views.swift      cartão de vidro e separadores
Sources/Model.swift      música, temporizador, bateria e ficheiros
Sources/Focus.swift      listas e sorteio de álbuns
Sources/AutoNext.swift   deteção do fim do álbum
Sources/Session.swift    blocos de foco e pausas
Sources/FocusLog.swift   tempo de foco por dia
Sources/HotKey.swift     atalho de teclado
Sources/History.swift    histórico e calendário
Sources/Extras.swift     calendário, meteorologia e Bluetooth
Sources/Snap.swift       divisão do ecrã por arrastamento
Sources/Widget.swift     widget na secretária
Sources/FullScreen.swift capa em ecrã inteiro e controlos partilhados
Sources/Theme.swift      cor tirada da capa
Sources/Covers.swift     capas guardadas no Mac
Sources/Shot.swift       capturas do README, com dados de exemplo
Sources/Headphones.swift bateria dos fones
build.sh                 compila e cria Ilha.app
```

Feita com **Swift**, **SwiftUI** e **AppKit**, mais EventKit, IOBluetooth e AppleScript. Sem bibliotecas externas.

## Testes e limites

```bash
./Ilha.app/Contents/MacOS/Ilha --test-autonext
./Ilha.app/Contents/MacOS/Ilha --test-session
./Ilha.app/Contents/MacOS/Ilha --test-snap
./Ilha.app/Contents/MacOS/Ilha --test-colors
./Ilha.app/Contents/MacOS/Ilha --test-windows
```

- Há testes automáticos para a deteção do fim do álbum e a contagem das sessões, ambos com dados simulados.
- Desenvolvida e compilada em macOS 26 num Mac com Apple Silicon. Muitas funções ainda não foram experimentadas no uso real.
- Só reconhece o Spotify e a app Música.
- Não tem equalizador, informação no ecrã bloqueado, receção de ficheiros de Android nem assistente de IA.

## Desinstalar

Sai da app e apaga `/Applications/Ilha.app` e a pasta `~/Library/Application Support/Ilha`.
