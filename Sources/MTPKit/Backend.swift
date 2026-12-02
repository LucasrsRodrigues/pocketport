import Foundation

/// Aparelho conectado: o que FetchDeviceInfo + FetchStorages devolvem depois do Initialize.
public struct MTPConnection: Sendable, Equatable {
    public var info: DeviceInfo
    public var storages: [Storage]

    public init(info: DeviceInfo, storages: [Storage]) {
        self.info = info
        self.storages = storages
    }
}

/// Tudo o que o app pede ao aparelho. A Kalam faz uma coisa de cada vez (main.lockMtp);
/// as implementações enfileiram as chamadas.
public protocol MTPBackend: AnyObject, Sendable {
    func connect() async throws -> MTPConnection
    /// Relê o aparelho (FetchDeviceInfo). Erro = desconectado ou trocado.
    func ping() async throws -> DeviceInfo
    func storages() async throws -> [Storage]
    func list(storage: UInt32, path: String, skipHidden: Bool) async throws -> [RemoteEntry]
    func makeDirectory(storage: UInt32, path: String) async throws
    func rename(storage: UInt32, path: String, newName: String) async throws
    func delete(storage: UInt32, paths: [String]) async throws
    /// Copia `sources` para a pasta `destination`. Mac → aparelho: caminhos do Mac; aparelho → Mac: caminhos do aparelho.
    func transfer(_ direction: TransferDirection, storage: UInt32, sources: [String], destination: String,
                  progress: @escaping @Sendable (TransferProgress) -> Void) async throws
    func disconnect() async
}
