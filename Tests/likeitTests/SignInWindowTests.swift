import Foundation
import Testing
import WebKit
@testable import likeit

@MainActor struct SignInWindowTests {
    @Test func onlyWebPagesOpen() {
        for address in ["http://localhost:3000/login", "HTTPS://login.example.com", "about:blank"] {
            #expect(SignInWindow.allows(URL(string: address)!))
        }
        for address in ["file:///etc/hosts", "mailto:a@b.c", "likeit://show?file=/x", "mdfile:///x",
                        "javascript:alert(1)", "data:text/html,x", "msauth://x"] {
            #expect(!SignInWindow.allows(URL(string: address)!))
        }
    }

    /// A worker started in the window would lend live frames its internet access. A private
    /// WebKit switch turns them off: this fails when it's gone.
    @Test func workersCanBeTurnedOff() {
        #expect(SignInWindow.turnOffWorkers(WKPreferences()))
    }

    @Test func titleShowsWhereAPasswordGoes() {
        #expect(SignInWindow.host(of: URL(string: "http://localhost:3000/login")!) == "localhost:3000")
        #expect(SignInWindow.host(of: URL(string: "https://user@login.example.com/a?b=localhost")!) == "login.example.com")
        #expect(SignInWindow.host(of: URL(string: "about:blank#https://login.example.com")!) == "about:blank")
        // Cyrillic а: it mustn't pass for the Latin one.
        #expect(SignInWindow.host(of: URL(string: "https://\u{0430}pple.com/")!).hasPrefix("xn--"))
    }
}
