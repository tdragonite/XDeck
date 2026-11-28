import Foundation
import WebKit

struct WebViewConfigurations {
    enum OnLoadScript {
        case global
        case findUserName
        case findThemeColor
        case clickForYouTab
        case hidePostArea
        case clickFollowingTab
        case hideSideHeader
        case hideAds
        case detectMediaOverlay(columnIndex: Int)

        var scriptContent: String {
            switch self {
            case .global: return WebViewConfigurations.global
            case .findUserName: return WebViewConfigurations.findUserName
            case .findThemeColor: return WebViewConfigurations.findThemeColor
            case .clickForYouTab: return WebViewConfigurations.clickForYouTab
            case .hidePostArea: return WebViewConfigurations.hidePostArea
            case .clickFollowingTab: return WebViewConfigurations.clickFollowingTab
            case .hideSideHeader: return WebViewConfigurations.hideSideHeader
            case .hideAds: return WebViewConfigurations.hideAds
            case .detectMediaOverlay(let columnIndex): return WebViewConfigurations.detectMediaOverlay(columnIndex: columnIndex)
            }
        }

        var runAfterLoad: Bool {
            switch self {
            case .findUserName, .findThemeColor, .clickForYouTab, .clickFollowingTab, .hideSideHeader, .hidePostArea, .hideAds:
                return true
            case .global, .detectMediaOverlay:
                return false
            }
        }
    }

    static let handlerName = "handler";

    static func makeConfiguration(onLoadScripts: [OnLoadScript]) -> WKWebViewConfiguration {
        let script = [
            onLoadScripts.filter({ !$0.runAfterLoad }).map(\.scriptContent).joined(separator: "\n"),
            wrapOnLoad(contents: onLoadScripts.filter({ $0.runAfterLoad }).map(\.scriptContent)),
        ].joined(separator: "\n")
        let configuration = WKWebViewConfiguration()
        let userContentController = WKUserContentController()
        configuration.userContentController = userContentController
        let userScript = WKUserScript(
            source: script,
            injectionTime: .atDocumentStart, forMainFrameOnly: true)
        userContentController.addUserScript(userScript)
        return configuration
    }

    private static let global: String = """
        window.onerror = function(msg, url, line, column, error) {
            const message = JSON.stringify({ type: "debug", body: `❌️ ${msg}` });
            webkit.messageHandlers.\(Self.handlerName).postMessage(message);
        };
        window.console.error = function(msg) {
            const message = JSON.stringify({ type: "debug", body: `❌️ ${msg}` });
            webkit.messageHandlers.\(Self.handlerName).postMessage(message);
        };
        window.console.warn = function(msg) {
            const message = JSON.stringify({ type: "debug", body: `⚠️ ${msg}` });
            webkit.messageHandlers.\(Self.handlerName).postMessage(message);
        };
        window.console.info = function(msg) {
            const message = JSON.stringify({ type: "debug", body: `ℹ️ ${msg}` });
            webkit.messageHandlers.\(Self.handlerName).postMessage(message);
        };
        window.console.log = function(msg) {
            const message = JSON.stringify({ type: "debug", body: `ℹ️ ${msg}` });
            webkit.messageHandlers.\(Self.handlerName).postMessage(message);
        };

        \(getElementsByXPath)

        \(waitForElement)
    """

    private static let hidePostArea: String = """
        const style = document.createElement('style');
        style.type = 'text/css';
        style.innerHTML = "div:has(> main):has(> :nth-child(4)) > main div:has(> div > div[role='progressbar']) { display: none; }";
        document.querySelector('head').appendChild(style);
    """

    private static let findUserName: String = """
        const profileLink = "a[aria-label='Profile'], a[data-testid='AppTabBar_Profile_Link']";
        const sendUserName = (userName) => {
            const message = JSON.stringify({ type: "userName", body: userName });
            webkit.messageHandlers.\(Self.handlerName).postMessage(message);
        };

        waitForElement(profileLink, 0, (element) => {
            const href = element.getAttribute('href') || element.href || '';
            let userName = null;
            try {
                const url = new URL(href, window.location.origin);
                const segments = url.pathname.split('/').filter(Boolean);
                userName = segments[0] || null;
            } catch (_) {}
            if (userName) {
                sendUserName(userName);
            }
        });

        // X's newer web UI has no data-testid and the aria-label is translated: find the profile link by its href
        waitForElement("nav:has(a[href='/notifications']) a[href='/home']", 0, (home) => {
            if (document.querySelector(profileLink)) return;
            const sections = /^\\/(home|explore|notifications|messages|search|settings|compose|bookmarks|jobs|lists|communities|premium)$/;
            const link = [...home.closest('nav').querySelectorAll('a[href]')]
                .find((a) => /^\\/\\w{1,15}$/.test(a.getAttribute('href')) && !sections.test(a.getAttribute('href')));
            if (link) sendUserName(link.getAttribute('href').slice(1));
        });
    """

    private static let findThemeColor: String = """
        waitForElement("meta[name='theme-color']", 0, (meta) => {
            // The theme-color meta tag can be rewritten multiple times while the SPA hydrates
            // (e.g. a default value first, then the value derived from the night_mode cookie),
            // so wait for it to stop changing before reporting it back.
            let debounceTimer = null;
            const reportWhenStable = () => {
                clearTimeout(debounceTimer);
                debounceTimer = setTimeout(() => {
                    const message = JSON.stringify({ type: "themeColor", body: meta.getAttribute('content') });
                    webkit.messageHandlers.\(Self.handlerName).postMessage(message);
                }, 500);
            };
            new MutationObserver(reportWhenStable).observe(meta, { attributes: true, attributeFilter: ['content'] });
            reportWhenStable();
        });
    """

    private static let hideSideHeader: String = """
        const style = document.createElement('style');
        style.type = 'text/css';
        style.innerHTML = "header { display: none !important; }";
        document.querySelector('head').appendChild(style);

        \(hideBottomBar)
        """

    private static let clickForYouTab: String = """
        waitForElement("a[href='/home'][role='tab']", 0, (element) => {
            element.click();
        });
        """

    private static let clickFollowingTab: String = """
        waitForElement("a[href='/home'][role='tab']", 1, (element) => {
            element.click();
        });
        """

    private static func wrapOnLoad(contents: [String]) -> String {
        return """
            \(waitForElement)
            document.addEventListener('DOMContentLoaded', () => {
                \(contents.map {
                    """
                    (() => {
                        \($0)
                    })();
                    """
                }.joined(separator: "\n"))
            });
            """
    }

    private static let waitForElement: String = """
        function waitForElement(selector, index, callback, once=true) {
            const observer = new MutationObserver((mutationsList, observer) => {
                const element = document.querySelectorAll(selector)[index];
                if (element) {
                    callback(element);
                    if (once) {
                        observer.disconnect();
                    }
                }
            });
            observer.observe(document.body, { childList: true, subtree: true });
        }
        """

    // In narrow columns X's newer web UI shows a horizontal bottom bar (the side menu stays)
    private static let hideBottomBar: String = """
        (() => {
            new MutationObserver(() => document.querySelectorAll('nav').forEach((nav) => {
                if (nav.querySelector('[data-testid^="AppTabBar_"]')) return; // older web UI: leave it alone
                const box = nav.getBoundingClientRect();
                if (box.width <= box.height * 2 || !nav.querySelector('a[href="/home"]') || !nav.querySelector('a[href="/notifications"]')) return;
                const bar = getComputedStyle(nav.parentElement).position === 'sticky' ? nav.parentElement : nav;
                bar.style.setProperty('display', 'none', 'important');
            })).observe(document.documentElement, { childList: true, subtree: true });

            // chat lives in a shadow DOM and keeps 68px free for that bar
            if (/^[/](i[/]chat|messages)/.test(location.pathname)) setInterval(() => {
                if (innerWidth >= 700) return;
                document.querySelectorAll('*').forEach((host) => {
                    if (!host.shadowRoot || host.shadowRoot.getElementById('xdeck-chat')) return;
                    const style = host.shadowRoot.appendChild(document.createElement('style'));
                    style.id = 'xdeck-chat';
                    style.textContent = '[style*="padding-bottom: 68px"] { padding-bottom: 0 !important; }';
                });
            }, 1000);
        })();
    """

    private static let getElementsByXPath: String = """
        function getElementsByXPath(xpath, parent) {
          let results = [];
          let query = document.evaluate(
            xpath,
            parent || document,
            null,
            XPathResult.ORDERED_NODE_SNAPSHOT_TYPE,
            null
          );
          for (let i = 0, length = query.snapshotLength; i < length; i++) {
            results.push(query.snapshotItem(i));
          }
          return results;
        }
        """

    static let hideAds: String = """
        function hideAds() {
          const cells = document.querySelectorAll('div[data-testid="cellInnerDiv"]');
          cells.forEach((cell) => {
            // Ads carry *-impression-pixel elements; placementTracking alone also wraps regular video tweets
            if (cell.querySelector('[data-testid$="-impression-pixel"]')) {
              cell.style.display = "none";
            }
          });

          if (!cells.length && location.pathname === '/home') hideTimelineAds();
        }

        // X's newer web UI has no cellInnerDiv: there, regular posts link to their own address and ads don't
        function hideTimelineAds() {
          if (!document.getElementById('xdeck-ads')) {
            const style = document.head.appendChild(document.createElement('style'));
            style.id = 'xdeck-ads';
            // collapsed, not display:none, because the list is virtualized
            style.textContent = '[data-xdeck-ad] { height: 1px !important; min-height: 0 !important; overflow: hidden !important; padding: 0 !important; border: 0 !important; visibility: hidden !important; }';
          }
          const posts = [...document.querySelectorAll('article')].filter((a) => !a.parentElement.closest('article'));
          // a regular post has a link to its own address (data-href), an ad doesn't; unknown posts stay visible
          const ownLink = posts.map((post) => {
            const own = (post.closest('[data-href]') || post.querySelector('[data-href]'))?.getAttribute('data-href');
            return own ? [...post.querySelectorAll('a[href]')].some((a) => a.getAttribute('href') === own) : null;
          });
          posts.forEach((post, i) => {
            const cell = post.closest('li');
            (cell ? cell.firstElementChild : post).toggleAttribute('data-xdeck-ad',
              Boolean(ownLink.includes(true) && ownLink[i] === false && post.textContent.trim()));
          });
        }

        if (!window.hideAdsMutationObserver) {
          let hideAdsTimer;
          let observer = new MutationObserver(() => {
            clearTimeout(hideAdsTimer);
            hideAdsTimer = setTimeout(hideAds, 100);
          });

          observer.observe(document.body, {
            childList: true,
            subtree: true,
          });

          window.hideAdsMutationObserver = observer;
        }

        hideAds();
        """

    static let showAds: String = """
        (() => {
          if (window.hideAdsMutationObserver) {
            window.hideAdsMutationObserver.disconnect();
            window.hideAdsMutationObserver = null;
          }
          document.querySelectorAll('[data-xdeck-ad]').forEach((el) => el.removeAttribute('data-xdeck-ad'));

          const cells = document.querySelectorAll('div[data-testid="cellInnerDiv"]');
          cells.forEach((cell) => {
            if (cell.querySelector('[data-testid$="-impression-pixel"]')) {
              cell.style.display = "flex";
            }
          });
        })();
    """

    private static func detectMediaOverlay(columnIndex: Int) -> String {
        return """
            (function() {
                var mediaExpanded = false;
                const originalPushState = history.pushState;
                history.pushState = function() {
                    originalPushState.apply(this, arguments);
                    const url = window.location.href;
                    if (!mediaExpanded && /\\/(photo|video)\\/\\d+/.test(url)) {
                        mediaExpanded = true;
                        const message = JSON.stringify({ type: "mediaOverlay", body: String(\(columnIndex)) });
                        webkit.messageHandlers.\(Self.handlerName).postMessage(message);
                    }
                };
                window.addEventListener('popstate', function() {
                    const url = window.location.href;
                    if (mediaExpanded && !/\\/(photo|video)\\/\\d+/.test(url)) {
                        mediaExpanded = false;
                        const message = JSON.stringify({ type: "mediaOverlay", body: "close" });
                        webkit.messageHandlers.\(Self.handlerName).postMessage(message);
                    }
                });
            })();
        """
    }
}

