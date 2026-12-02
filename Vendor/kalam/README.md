# kalam (biblioteca USB do OpenMTP)

O Pocketport fala com o aparelho pela **kalam**, a biblioteca MTP do [OpenMTP](https://github.com/ganeshrvel/openmtp) (Go, `ffi/kalam`), carregada com `dlopen` em `Sources/MTPKit/Kalam.swift`. Ela vai dentro do app, em `Contents/Resources/bin/arm64`.

| Arquivo | Origem | Licença |
| --- | --- | --- |
| `kalam.dylib`, `kalam-seg5.dylib` | OpenMTP 3.3.0 (`Contents/Resources/bin/arm64`) | MIT, © Ganesh Rathinavel ([LICENSE-OpenMTP.txt](LICENSE-OpenMTP.txt)) |
| `libusb.dylib`, `libusb-seg5.dylib` | libusb, como distribuída no OpenMTP | LGPL-2.1 ([libusb/libusb](https://github.com/libusb/libusb)) |
| `kalam.h` | OpenMTP | MIT |

A libusb é ligada dinamicamente e pode ser trocada por outra versão compatível no mesmo lugar. O código-fonte dela está em https://github.com/libusb/libusb.

A versão `-seg5` é a que o OpenMTP usa em Apple silicon com macOS 26 ou mais novo; o Pocketport escolhe sozinho, como o `binaries.js` do OpenMTP. Só há binários arm64 aqui, então o app é só para Apple silicon.
