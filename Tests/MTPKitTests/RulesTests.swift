import Foundation
@testable import MTPKit
import Testing

@Suite("Regras do MTP (MECHANICS.md)")
struct RulesTests {
    @Test func fileExtension() {
        #expect(MTPRules.fileExtension("foto.JPG", isFolder: false) == "JPG")
        #expect(MTPRules.fileExtension("backup.tar.gz", isFolder: false) == "tar.gz")
        #expect(MTPRules.fileExtension("LEIAME", isFolder: false) == "")
        #expect(MTPRules.fileExtension("pasta.com.ponto", isFolder: true) == "")
    }

    @Test func phoneDateIsUTC() throws {
        let d = try #require(MTPRules.phoneDate("2026-12-01T18:10:22.000Z"))
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        #expect(cal.component(.hour, from: d) == 18)
        #expect(MTPRules.phoneDate("lixo") == nil)
    }

    @Test func paths() {
        #expect(MTPRules.join("/", "DCIM") == "/DCIM")
        #expect(MTPRules.join("/DCIM", "Camera") == "/DCIM/Camera")
        #expect(MTPRules.parent("/DCIM/Camera") == "/DCIM")
        #expect(MTPRules.parent("/DCIM") == "/")
        #expect(MTPRules.lastComponent("/DCIM/Camera/a.jpg") == "a.jpg")
    }

    @Test func nameInUse() {
        #expect(MTPRules.nameConflicts("fotos", existing: ["Fotos"]))
        // Só trocar maiúsculas do próprio item é permitido.
        #expect(!MTPRules.nameConflicts("fotos", existing: ["Fotos"], renaming: "Fotos"))
    }

    @Test func uniqueName() {
        #expect(MTPRules.uniqueName("a.jpg", taken: []) == "a.jpg")
        #expect(MTPRules.uniqueName("a.jpg", taken: ["A.jpg"]) == "a 2.jpg")
        #expect(MTPRules.uniqueName("a.jpg", taken: ["a.jpg", "a 2.jpg"]) == "a 3.jpg")
        #expect(MTPRules.uniqueName("Pasta", taken: ["Pasta"]) == "Pasta 2")
    }

    @Test func replyParsing() {
        let ok = Reply(#"{"error":null,"errorType":"","data":[1,2]}"#)
        #expect(ok.error == nil)
        #expect((ok.data as? [Int]) == [1, 2])
        let locked = Reply(#"{"error":"device locked","errorType":"ErrorDeviceLocked","data":null}"#)
        #expect(locked.error?.kind == "ErrorDeviceLocked")
        #expect(locked.error?.isLocked == true)
        #expect(locked.data == nil)
        #expect(Reply("não é json").error?.kind == "ErrorGeneral")
    }

    @Test func progressMapping() {
        let p = KalamBackend.progress(["fullPath": "/a.jpg", "speed": 12.5, "totalFiles": 3, "filesSent": 1,
                                       "bulkFileSize": ["total": 300, "sent": 100],
                                       "activeFileSize": ["total": 100, "sent": 50]])
        #expect(p.currentPath == "/a.jpg")
        #expect(p.speedMBps == 12.5)
        #expect(p.sentBytes == 100 && p.totalBytes == 300)
        #expect(p.activeSentBytes == 50)
    }

    @Test func friendlyErrorsAreInPortuguese() {
        for kind in ["ErrorDeviceLocked", "ErrorAllowStorageAccess", "ErrorMtpDetectFailed", "ErrorFileTransfer", "NoLibrary", "Qualquer"] {
            let f = FriendlyError(MTPError(kind: kind), deviceName: "Pixel 8")
            #expect(!f.title.isEmpty, "\(kind) sem título")
            #expect(!f.detail.isEmpty, "\(kind) sem detalhe")
        }
    }

    @Test func deviceKind() {
        #expect(DeviceKind.from(manufacturer: "Amazon", model: "Kindle Paperwhite") == .kindle)
        #expect(DeviceKind.from(manufacturer: "Google", model: "Pixel 8") == .android)
        #expect(DeviceInfo(manufacturer: "Google", model: "Pixel 8").displayName == "Pixel 8")
    }
}
