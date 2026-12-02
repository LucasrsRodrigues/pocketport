<p align="center">
  <img src="docs/images/banner.png" alt="Pocketport, arquivos do Android e do Kindle no Mac" width="100%">
</p>

<p align="center">
  <a href="https://github.com/LucasrsRodrigues/pocketport/releases/latest"><b>Baixar o .dmg</b></a> ·
  macOS 15 ou mais novo · Apple silicon · GPL-3.0
</p>

O **Pocketport** passa arquivos entre o Mac e um celular Android ou um Kindle pelo cabo USB. É um app nativo em Swift e SwiftUI que usa a mesma biblioteca MTP do [OpenMTP](https://github.com/ganeshrvel/openmtp), com uma interface pensada para não travar e não exigir cliques: ligou o cabo, o aparelho aparece.

<p align="center">
  <img src="docs/images/screens/02-navegando-claro.png" alt="Este Mac à esquerda, Pixel 8 à direita" width="90%">
</p>

## O que ele faz

- **Conecta sozinho.** Não tem botão “Conectar”: o app percebe o cabo (IOKit) e tenta de novo a cada 2 s. Se o celular estiver bloqueado ou sem “Transferência de arquivos”, a tela diz exatamente o que fazer.
- **Dois painéis** — Este Mac e o aparelho — com lista ou grade, busca, migalhas do caminho e espaço livre. Dá para trocar o lado do Mac nos Ajustes.
- **Copiar** arrastando entre os painéis, do Finder para o aparelho, pelas setas do meio ou com ⇧⌘C. A barra mostra progresso, velocidade e tempo restante; o aviso no fim tem “Mostrar” e a % aparece no Dock.
- **Nome que já existe** no destino: Substituir, Manter os dois ou Pular, com “fazer o mesmo para os outros” (ou uma regra fixa nos Ajustes).
- **Kindle:** abre direto em `documents` e avisa sobre EPUB. Kindles antigos, que aparecem como disco, entram pela barra lateral com “Abrir aqui”.
- **Ejetar** (⌘E) fecha a sessão e só reconecta quando o cabo for ligado de novo.
- **Barra de menu** com o aparelho ligado, espaço livre e a cópia em andamento.

<p align="center">
  <img src="docs/images/screens/03-copiando-escuro.png" alt="Cópia em andamento no tema escuro" width="90%">
</p>

## Atalhos

| Ação | Atalho |
| --- | --- |
| Copiar para o outro lado | ⇧⌘C |
| Nova pasta | ⇧⌘N |
| Apagar / mover para a Lixeira | ⌘⌫ |
| Pasta acima · voltar · avançar | ⌘↑ · ⌘[ · ⌘] |
| Trocar de lado | ⌃⇥ |
| Atualizar | ⌘R |
| Mostrar arquivos ocultos | ⇧⌘. |
| Ejetar | ⌘E |
| Cancelar cópia | ⌘. |

## Instalação

1. Baixe o `Pocketport-<versão>.dmg` na página de [Releases](https://github.com/LucasrsRodrigues/pocketport/releases/latest).
2. Abra o `.dmg` e arraste o **Pocketport** para **Aplicativos**.
3. Na primeira vez, o macOS bloqueia a abertura (veja abaixo).

### Por que o macOS avisa na primeira vez

O Pocketport ainda não é assinado com um certificado Developer ID nem notarizado pela Apple (isso exige a conta paga do Apple Developer Program). O app é assinado localmente (“ad-hoc”), então o Gatekeeper mostra que não consegue verificá-lo. Para liberar:

1. Abra o Pocketport uma vez e feche o aviso.
2. Vá em **Ajustes do Sistema → Privacidade e Segurança**, role até o aviso sobre o Pocketport e clique em **Abrir Mesmo Assim**.

Ou, pelo Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Pocketport.app
```

Confira o arquivo baixado com o `.sha256` publicado junto:

```bash
shasum -a 256 -c Pocketport-1.0.0.dmg.sha256
```

## Antes de usar

- **Android:** desbloqueie a tela e, na notificação “USB”, escolha **Transferência de arquivos**.
- **Feche o OpenMTP e o Android File Transfer**: só um app pode falar com o aparelho de cada vez.
- O cancelamento acontece **depois do arquivo atual** (a biblioteca não interrompe um arquivo no meio).
- No aparelho não há Lixeira: apagar pede confirmação e não dá para desfazer.

## Compilar a partir do código

Precisa do Xcode 16 ou mais novo e do [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
open Pocketport.xcodeproj
```

Sem cabo, dá para rodar com um aparelho de mentira: no Xcode, em **Product › Scheme › Edit Scheme › Run › Environment Variables**, defina `POCKETPORT_FAKE` como `android`, `kindle` ou `locked`.

Outras ferramentas do pacote:

```bash
swift test                        # regras de MTP, ordenação, fila de cópia
swift run Brand                   # ícone do app, banner e fundo do .dmg
swift run Snapshots               # telas em PNG (claro/escuro) em docs/images/screens
scripts/release.sh                # dist/Pocketport-<versão>.dmg + .sha256
```

## Estrutura

```
App/                 alvo do app (@main, Info.plist, ícone)
Sources/MTPKit       ponte com a kalam (dlopen), regras de MTP, aparelho de mentira
Sources/Core         estado do aparelho, pastas do Mac, fila de cópia, IOKit e discos
Sources/DesignSystem tokens, componentes e marca (iguais ao Figma)
Sources/AppUI        telas SwiftUI, ajustes, barra de menu
Vendor/kalam         biblioteca USB do OpenMTP (veja Vendor/kalam/README.md)
```

## Créditos e licença

O Pocketport é distribuído sob a **GPL-3.0** ([LICENSE](LICENSE)).

A comunicação USB/MTP é da **kalam**, do [OpenMTP](https://github.com/ganeshrvel/openmtp) de Ganesh Rathinavel (MIT), e da [libusb](https://github.com/libusb/libusb) (LGPL-2.1). Detalhes em [Vendor/kalam/README.md](Vendor/kalam/README.md).
