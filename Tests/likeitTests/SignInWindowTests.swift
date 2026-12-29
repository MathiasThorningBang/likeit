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

    @Test func titleShowsWhereAPasswordGoes() {
        #expect(SignInWindow.host(of: URL(string: "http://localhost:3000/login")!) == "localhost:3000")
        #expect(SignInWindow.host(of: URL(string: "https://user@login.example.com/a?b=localhost")!) == "login.example.com")
        #expect(SignInWindow.host(of: URL(string: "about:blank#https://login.example.com")!) == "about:blank")
        // Cyrillic а: it mustn't pass for the Latin one.
        #expect(SignInWindow.host(of: URL(string: "https://\u{0430}pple.com/")!).hasPrefix("xn--"))
    }

    private func cookie(_ name: String, _ value: String, domain: String = "localhost") -> HTTPCookie {
        HTTPCookie(properties: [.name: name, .value: value, .domain: domain, .path: "/"])!
    }

    /// Only the dev server's cookies go back, and only what the window changed: one the
    /// frames got or renewed meanwhile stays.
    @Test func onlyTheWindowsChangesGoBack() async {
        let data = WKWebsiteDataStore.nonPersistent()
        let frames = data.httpCookieStore
        let before = [cookie("kept", "1"), cookie("out", "1"), cookie("changed", "1")]
        for one in [cookie("kept", "renewed"), cookie("out", "1"), cookie("changed", "1"),
                    cookie("meanwhile", "1"), cookie("out", "1", domain: "127.0.0.1")] {
            await frames.setCookie(one)
        }
        await SignInWindow.change(frames, host: "localhost", from: before,
                                  to: [cookie("kept", "1"), cookie("changed", "2"), cookie("new", "1")])
        let after = await frames.allCookies().map { "\($0.domain) \($0.name)=\($0.value)" }.sorted()
        #expect(after == ["127.0.0.1 out=1", "localhost changed=2", "localhost kept=renewed",
                          "localhost meanwhile=1", "localhost new=1"])
        _ = data
    }

    /// As the app gets them: read from a store, which says more than a cookie made by hand.
    private func stored(_ cookie: HTTPCookie) async -> HTTPCookie {
        let data = WKWebsiteDataStore.nonPersistent()
        await data.httpCookieStore.setCookie(cookie)
        let cookie = await data.httpCookieStore.allCookies()[0]
        return cookie
    }

    /// A sliding session: the same value, only the expiry moved on.
    @Test func aRenewedExpiryGoesBack() async {
        let data = WKWebsiteDataStore.nonPersistent()
        func until(_ date: Date) -> HTTPCookie {
            HTTPCookie(properties: [.name: "session", .value: "1", .domain: "localhost", .path: "/", .expires: date])!
        }
        let (old, new) = (Date(timeIntervalSinceNow: 600), Date(timeIntervalSinceNow: 7200))
        await data.httpCookieStore.setCookie(until(old))
        let (before, after) = (await stored(until(old)), await stored(until(new)))
        await SignInWindow.change(data.httpCookieStore, host: "localhost", from: [before], to: [after])
        let expiry = await data.httpCookieStore.allCookies().first?.expiresDate
        #expect(abs((expiry ?? old).timeIntervalSince(new)) < 2)
    }

    /// The window only loaded a page, or one of its cookies ran out: what the frames signed
    /// in or out of since stays.
    @Test func whatTheFramesDidSinceStays() async {
        let data = WKWebsiteDataStore.nonPersistent()
        let store = data.httpCookieStore
        func until(_ name: String, _ value: String, _ seconds: Double) -> HTTPCookie {
            HTTPCookie(properties: [.name: name, .value: value, .domain: "localhost", .path: "/",
                                    .expires: Date(timeIntervalSinceNow: seconds)])!
        }
        await store.setCookie(until("session", "theirs", 600))
        await store.setCookie(until("token", "renewed", 600))
        var before: [HTTPCookie] = [], after: [HTTPCookie] = []
        for cookie in [until("session", "old", 600), until("out", "1", 600), until("token", "first", -1)] {
            // A store doesn't keep one that has run out.
            if cookie.name == "token" { before.append(cookie) } else { before.append(await stored(cookie)) }
        }
        for cookie in [until("session", "old", 7200), until("out", "1", 7200)] { after.append(await stored(cookie)) }
        await SignInWindow.change(store, host: "localhost", from: before, to: after)
        let kept = await store.allCookies().map { "\($0.name)=\($0.value)" }.sorted()
        #expect(kept == ["session=theirs", "token=renewed"])
    }

    @Test func copyingInMakesTheWindowStartAsTheFramesAre() async {
        let (from, to) = (WKWebsiteDataStore.nonPersistent(), WKWebsiteDataStore.nonPersistent())
        await from.httpCookieStore.setCookie(cookie("session", "new"))
        await from.httpCookieStore.setCookie(cookie("wide", "1", domain: ".localhost"))
        await from.httpCookieStore.setCookie(cookie("service", "1", domain: "login.example.com"))
        await to.httpCookieStore.setCookie(cookie("session", "old"))
        await to.httpCookieStore.setCookie(cookie("stale", "1"))
        await to.httpCookieStore.setCookie(cookie("remembered", "1", domain: "login.example.com"))
        await SignInWindow.mirrorCookies(of: "localhost", from: from.httpCookieStore, to: to.httpCookieStore)
        let after = await to.httpCookieStore.allCookies().map { "\($0.domain) \($0.name)=\($0.value)" }.sorted()
        #expect(after == [".localhost wide=1", "localhost session=new", "login.example.com remembered=1"])
    }
}
