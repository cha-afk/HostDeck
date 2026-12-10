import Foundation
import Testing
@testable import HostDeckCore

struct CoreTests {
    @Test func testQuickConnect() {
        #expect(QuickConnect.parse("root@1.2.3.4") == QuickConnect(proto: .ssh, user: "root", address: "1.2.3.4", port: 22))
        #expect(QuickConnect.parse("ssh deploy@web:2222") == QuickConnect(proto: .ssh, user: "deploy", address: "web", port: 2222))
        #expect(QuickConnect.parse("rdp admin@198.51.100.24") == QuickConnect(proto: .rdp, user: "admin", address: "198.51.100.24", port: 3389))
        #expect(QuickConnect.parse("vnc://studio@mac.local:5901") == QuickConnect(proto: .vnc, user: "studio", address: "mac.local", port: 5901))
        #expect(QuickConnect.parse("[::1]:2200") == QuickConnect(proto: .ssh, user: "", address: "::1", port: 2200))
        #expect(QuickConnect.parse("fe80::1")?.address == "fe80::1")
        #expect(QuickConnect.parse("") == nil)
        #expect(QuickConnect.parse("host:notaport") == nil)
        #expect(QuickConnect.parse("host:99999") == nil)
        #expect(QuickConnect.parse("ftp://host") == nil)
    }

    @Test func testLaunchPlans() throws {
        var h = RemoteHost(name: "web", address: "203.0.113.10", proto: .ssh)
        let root = Identity(username: "root")
        #expect(try Launcher.plan(h, root) == .terminal(executable: "/usr/bin/ssh", args: ["-p", "22", "--", "root@203.0.113.10"]))
        h.proto = .sftp
        #expect(try Launcher.plan(h, root) == .terminal(executable: "/usr/bin/sftp", args: ["-P", "22", "--", "root@203.0.113.10"]))
        h.proto = .vnc; h.port = 5901
        #expect(try Launcher.plan(h, root) == .open(URL(string: "vnc://root@203.0.113.10:5901")!))
        h.proto = .rdp; h.port = 3389
        #expect(try Launcher.plan(h, Identity(username: "OFFICE\\admin")) == .rdp(host: "203.0.113.10", port: 3389, username: "admin", domain: "OFFICE"))
        #expect(try Launcher.plan(h, Identity(username: "admin@office.local")) == .rdp(host: "203.0.113.10", port: 3389, username: "admin@office.local", domain: ""))
        let url = try Launcher.externalRDP(h, Identity(username: "admin"))
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("full address:s:203.0.113.10:3389"))
        #expect(text.contains("username:s:admin"))
        try? FileManager.default.removeItem(at: url)
    }

    @Test func testRejectsInjection() throws {
        // a username that ssh would read as an option
        #expect(QuickConnect.parse("-oProxyCommand=x@host") == nil)
        #expect(QuickConnect.parse("ssh -oProxyCommand=touch@host") == nil)
        #expect(QuickConnect.parse("-host") == nil)
        let evil = RemoteHost(name: "", address: "-oProxyCommand=x", proto: .ssh)
        #expect(throws: LaunchError.self) { try Launcher.plan(evil, nil) }
        #expect(evil.problem != nil)
        // an extra line in the .rdp file would redirect drives
        let rdp = RemoteHost(name: "", address: "h\ndrivestoredirect:s:*", proto: .rdp)
        #expect(throws: LaunchError.self) { try Launcher.plan(rdp, nil) }
        #expect(throws: LaunchError.self) { try Launcher.externalRDP(rdp, nil) }
        let rdpUser = RemoteHost(name: "", address: "pc", proto: .rdp)
        #expect(throws: LaunchError.self) { try Launcher.plan(rdpUser, Identity(username: "a\r\nusername:s:b")) }
        #expect(throws: LaunchError.self) { try Launcher.plan(rdpUser, Identity(username: "a b")) }
        #expect(RemoteHost(name: "", address: "ok.example.com", proto: .ssh, identities: [Identity(username: "deploy")]).problem == nil)
    }

    @Test func testVNCAddresses() throws {
        let v6 = RemoteHost(name: "", address: "fe80::1", proto: .vnc)
        guard case .open(let url) = try Launcher.plan(v6, nil) else { Issue.record("expected .open"); return }
        #expect(url.absoluteString == "vnc://[fe80::1]:5900")
        #expect(Launcher.rdpFile(RemoteHost(name: "", address: "fe80::1", proto: .rdp), user: "").contains("full address:s:[fe80::1]:3389"))
        // odd but space-free characters must not crash
        let odd = RemoteHost(name: "", address: "a/b?c#d%", proto: .vnc)
        _ = try? Launcher.plan(odd, Identity(username: "x:y@z"))
    }

    @Test func testSSHConfig() {
        let hosts = SSHConfigImport.parse("""
        # comment
        Host web prod
          HostName 203.0.113.10
          User deploy
          Port 2222
        Host *
          User ignored
        Host nas
          HostName=10.0.0.5
        """)
        #expect(hosts.map(\.name) == ["web", "prod", "nas"])
        #expect(hosts[0].address == "203.0.113.10")
        #expect(hosts[0].port == 2222)
        #expect(hosts[0].identities.first?.username == "deploy")
        #expect(hosts[2].address == "10.0.0.5")
        #expect(hosts[2].identities.isEmpty)
    }

    @Test func testRDPImport() throws {
        let text = "screen mode id:i:2\r\nfull address:s:198.51.100.24:3390\r\nusername:s:OFFICE\\admin\r\n"
        var utf16 = Data([0xFF, 0xFE]); utf16.append(text.data(using: .utf16LittleEndian)!)
        let h = try #require(RDPFileImport.text(from: utf16).flatMap { RDPFileImport.parse($0, name: "Office") })
        #expect(h.address == "198.51.100.24")
        #expect(h.port == 3390)
        #expect(h.proto == .rdp)
        #expect(h.identities.map(\.username) == ["OFFICE\\admin"])
        #expect(RDPFileImport.parse("full address:s:pc.local\n", name: "x")?.port == 3389)
        #expect(RDPFileImport.parse("full address:s:[fe80::1]:3391\n", name: "x")?.address == "fe80::1")
        #expect(RDPFileImport.parse("screen mode id:i:2\n", name: "x") == nil)
        #expect(RDPFileImport.parse("full address:s:-evil\n", name: "x") == nil)
        #expect(RDPFileImport.parse("full address:s:pc\nusername:s:a b\n", name: "x") == nil)
    }

    @Test func testMergeAddsUsersToSameHost() {
        let saved = [RemoteHost(name: "Office", address: "198.51.100.24", proto: .rdp, identities: [Identity(username: "admin")])]
        let incoming = [
            RemoteHost(name: "a", address: "198.51.100.24", proto: .rdp, identities: [Identity(username: "admin")]),
            RemoteHost(name: "b", address: "198.51.100.24", proto: .rdp, identities: [Identity(username: "reception")]),
            RemoteHost(name: "c", address: "198.51.100.24", proto: .ssh, identities: [Identity(username: "root")]),
            RemoteHost(name: "d", address: "-bad", proto: .ssh),
        ]
        let r = HostMerge.merge(incoming, into: saved)
        #expect(r.newHosts == 1)
        #expect(r.newUsers == 1)
        #expect(r.hosts.count == 2)
        #expect(r.hosts[0].identities.map(\.username) == ["admin", "reception"])
    }

    @Test func testHostFileRoundTrip() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("hosts.json")
        let f = HostFile(url: url)
        #expect(try f.load() == [])
        let hosts = [RemoteHost(name: "a", address: "1.1.1.1", proto: .rdp, identities: [Identity(username: "x"), Identity(username: "y")])]
        try f.save(hosts)
        #expect(try f.load() == hosts)
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    @Test func testOldHostFileWithoutColourOrTagsLoads() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let old = #"[{"id":"7C1E5A52-0B7E-4E44-9A55-2F1B1B1B1B1B","name":"a","address":"1.1.1.1","port":22,"proto":"SSH","group":"","favorite":false,"identities":[]}]"#
        try Data(old.utf8).write(to: url)
        let h = try #require(try HostFile(url: url).load().first)
        #expect(h.color == nil && h.tagList.isEmpty)
    }

    @Test func testTagsParse() {
        #expect(Tags.parse(" prod, Client A ,,PROD, test ") == ["prod", "Client A", "test"])
        #expect(Tags.parse("") == [])
    }
}
