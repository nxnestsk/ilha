<img src="assets/icone.png" alt="Ícone da Ilha: uma ilha com uma palmeira" width="96">

# Ilha

![Swift 6](https://img.shields.io/badge/swift-6-orange)
![macOS 14.2+](https://img.shields.io/badge/macOS-14.2%2B-blue)
![Sem dependências](https://img.shields.io/badge/depend%C3%AAncias-nenhuma-green)

O notch do Mac transformado num pequeno centro de atividades, com um modo **Foco** que escolhe a música para trabalhar ou estudar.

<img src="assets/musica.png" alt="Separador da música" width="500">

## Porque existe

Começou como uma alternativa pessoal a apps de notch como a Sapphire: algo que eu pudesse usar e mudar à minha vontade, sem pagar e a perceber o que faz. A inspiração é a ideia; o código e o desenho são próprios.

Depois ganhou uma função que queria mesmo: quando me sento a **trabalhar ou estudar**, carrego num botão e começa a tocar um álbum do meu gosto, sem perder tempo a escolher. Os álbuns já ouvidos ficam marcados, e um **histórico** mostra o que ouvi em cada dia.

## Foco

<img src="assets/foco.png" alt="Lista de álbuns no Foco" width="500">

- Duas listas, **Trabalhar** e **Estudar**, com os álbuns que tu escolhes.
- Junta um álbum copiando o link no Spotify e carregando em **Colar álbum**.
- Escolhe pela capa ou carrega em **Sortear**.
- Só repete depois de todos terem tocado, e passa sozinha ao seguinte quando um acaba.

Não precisa de conta de programador, chaves nem palavras-passe.

## Histórico

<img src="assets/historico.png" alt="Histórico com calendário e álbuns mais ouvidos" width="740">

Calendário com as capas de cada dia, os mais ouvidos, linha do tempo, filtros e pesquisa. Regista apenas os álbuns postos a tocar pelo Foco.

*As capturas usam álbuns inventados.*

## Resto das funcionalidades

- Música do Spotify ou da app Música, com capa e controlos
- Volume por app
- Prateleira de ficheiros com AirDrop
- Temporizador, calendário e meteorologia
- Arrumar janelas em zonas
- Manter o Mac acordado, pausa para os olhos e aviso de ligações Bluetooth
- Oito cores de destaque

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
| Gravação de áudio do sistema | Ajustar o volume por app. O som é processado no momento e não é gravado |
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

As listas e o histórico ficam em `~/Library/Application Support/Ilha/`, em JSON sem cifra. As preferências ficam no sistema.

### Nota sobre a assinatura

A app é compilada no teu Mac e assinada localmente, sem certificado da Apple nem revisão por terceiros. O código é curto: lê-o antes de dar permissões. Depois de recompilar, o macOS pode voltar a pedi-las.

## Estrutura

```
Sources/App.swift        janela do notch, menu e arranque
Sources/Views.swift      cartão de vidro e separadores
Sources/Model.swift      música, temporizador, bateria e ficheiros
Sources/Focus.swift      listas e sorteio de álbuns
Sources/AutoNext.swift   deteção do fim do álbum
Sources/History.swift    histórico e calendário
Sources/Audio.swift      volume por app
Sources/Extras.swift     janelas, calendário, meteorologia e Bluetooth
Sources/Theme.swift      cores
build.sh                 compila e cria Ilha.app
```

Feita com **Swift**, **SwiftUI** e **AppKit**, mais Core Audio, EventKit, IOBluetooth e AppleScript. Sem bibliotecas externas.

## Testes e limites

```bash
./Ilha.app/Contents/MacOS/Ilha --test-autonext
```

- O único teste automático é o da deteção do fim do álbum, com leituras simuladas.
- Desenvolvida e compilada em macOS 26 num Mac com Apple Silicon. Muitas funções ainda não foram experimentadas no uso real.
- Só reconhece o Spotify e a app Música.
- Não tem equalizador, informação no ecrã bloqueado, receção de ficheiros de Android nem assistente de IA.

## Desinstalar

Sai da app e apaga `/Applications/Ilha.app` e a pasta `~/Library/Application Support/Ilha`.
