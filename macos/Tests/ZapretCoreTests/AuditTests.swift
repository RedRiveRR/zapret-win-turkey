import XCTest
import Darwin
@testable import ZapretCore

/// macOS denetimi (2026-12-07).
final class AuditTests: XCTestCase {
    private func release(_ tag: String, mac: Bool, draft: Bool = false, pre: Bool = false) -> [String: Any] {
        var assets: [[String: Any]] = [
            ["name": "RedRiveRR-Zapret-\(tag).zip", "browser_download_url": "https://github.com/RedRiveRR/zapret-win-turkey/releases/download/\(tag)/RedRiveRR-Zapret-\(tag).zip"],
            ["name": "SHA256SUMS.txt", "browser_download_url": "https://github.com/RedRiveRR/zapret-win-turkey/releases/download/\(tag)/SHA256SUMS.txt"],
        ]
        if mac {
            assets.append(["name": "RedRiveRR-Zapret-macOS-\(tag).zip",
                           "browser_download_url": "https://github.com/RedRiveRR/zapret-win-turkey/releases/download/\(tag)/RedRiveRR-Zapret-macOS-\(tag).zip"])
        }
        return ["tag_name": tag, "draft": draft, "prerelease": pre, "assets": assets]
    }

    /// En son sürüm yalnız Windows'a çıktıysa (v5.2.6, v5.2.7) Mac uygulaması güncelleme görmüyordu:
    /// sürüm listesinden Mac paketi olan en yeni sürüm seçilmeli.
    func testReleaseListPicksNewestWithMacAsset() throws {
        let list = [release("v5.2.7", mac: false), release("v5.2.6", mac: false), release("v5.2.5", mac: true), release("v5.2.4", mac: true)]
        let r = SelfUpdate.parseReleases(try JSONSerialization.data(withJSONObject: list))
        XCTAssertEqual(r?.version, "5.2.5")
        XCTAssertEqual(r?.assetName, "RedRiveRR-Zapret-macOS-v5.2.5.zip")
    }

    func testReleaseListSkipsDraftAndPrerelease() throws {
        let list = [release("v5.3.0", mac: true, draft: true), release("v5.2.9", mac: true, pre: true), release("v5.2.8", mac: true)]
        XCTAssertEqual(SelfUpdate.parseReleases(try JSONSerialization.data(withJSONObject: list))?.version, "5.2.8")
    }

    /// Sıra API'ye bırakılmaz: listede en büyük sürüm numarası seçilir.
    func testReleaseListUsesVersionOrder() throws {
        let list = [release("v5.2.4", mac: true), release("v5.2.10", mac: true), release("v5.2.5", mac: true)]
        XCTAssertEqual(SelfUpdate.parseReleases(try JSONSerialization.data(withJSONObject: list))?.version, "5.2.10")
    }

    func testReleaseListWithoutMacAssetIsNil() throws {
        let list = [release("v5.2.7", mac: false)]
        XCTAssertNil(SelfUpdate.parseReleases(try JSONSerialization.data(withJSONObject: list)))
        XCTAssertNil(SelfUpdate.parseReleases(Data("{}".utf8)))
    }

    /// GUI uygulamaları launchd'den 256 açık dosya sınırıyla başlar; her proxy bağlantısı 2 tanıtıcı kullanır.
    func testOpenFilesTarget() {
        XCTAssertEqual(ResourceLimits.desiredOpenFiles(soft: 256, hard: rlim_t(Int64.max), target: 8192), 8192)
        XCTAssertEqual(ResourceLimits.desiredOpenFiles(soft: 256, hard: 4096, target: 8192), 4096)
        XCTAssertEqual(ResourceLimits.desiredOpenFiles(soft: 10000, hard: rlim_t(Int64.max), target: 8192), 10000) // düşürülmez
    }

    func testRaiseOpenFiles() {
        let got = ResourceLimits.raiseOpenFiles(target: 4096)
        var rl = rlimit()
        getrlimit(RLIMIT_NOFILE, &rl)
        XCTAssertEqual(got, rl.rlim_cur)
        XCTAssertGreaterThanOrEqual(rl.rlim_cur, min(4096, rl.rlim_max))
    }

    /// Yardımcı sahip süreci istemcinin söylediğinden değil, çekirdekten (LOCAL_PEERPID) alır.
    func testHelperOwnerFromPeer() {
        XCTAssertEqual(HelperProtocol.owner(claimed: 1, peer: 4321), 4321)
        XCTAssertEqual(HelperProtocol.owner(claimed: 777, peer: 0), 777) // eşin pid'i okunamadıysa (eski çekirdek) beyan
    }
}
