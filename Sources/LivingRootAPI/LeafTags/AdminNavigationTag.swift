import Leaf

struct AdminNavigationTag: UnsafeUnescapedLeafTag {
    func render(_ ctx: LeafContext) throws -> LeafData {
        try ctx.requireParameterCount(5)

        let isDashboardActive = ctx.parameters[0].bool == true
        let isDevicesActive = ctx.parameters[1].bool == true
        let isTelemetryActive = ctx.parameters[2].bool == true
        let isAlertsActive = ctx.parameters[3].bool == true
        let csrfToken = ctx.parameters[4].string ?? ""

        return .string("""
        <header class="top-nav">
          <div class="top-nav-inner">
            <a class="brand-lockup" href="/admin/dashboard">
              <span class="brand-mark" aria-hidden="true"></span>
              <span>
                <span class="brand-title d-block">Living Root</span>
                <span class="brand-subtitle d-block">Admin console</span>
              </span>
            </a>

            <nav class="nav-links" aria-label="Admin sections">
              \(link(title: "Dashboard", href: "/admin/dashboard", active: isDashboardActive))
              \(link(title: "Devices", href: "/admin/devices", active: isDevicesActive))
              \(link(title: "Telemetry", href: "/admin/telemetry", active: isTelemetryActive))
              \(link(title: "Alerts", href: "/admin/alerts", active: isAlertsActive))
            </nav>

            <form class="logout-form" method="post" action="/admin/logout">
              <input type="hidden" name="csrfToken" value="\(csrfToken)">
              <button class="logout-button" type="submit">Sign out</button>
            </form>

            <details class="nav-menu">
              <summary aria-label="Open admin navigation">☰</summary>
              <div class="nav-menu-list">
                \(menuLink(title: "Dashboard", href: "/admin/dashboard", active: isDashboardActive))
                \(menuLink(title: "Devices", href: "/admin/devices", active: isDevicesActive))
                \(menuLink(title: "Telemetry", href: "/admin/telemetry", active: isTelemetryActive))
                \(menuLink(title: "Alerts", href: "/admin/alerts", active: isAlertsActive))
                <form method="post" action="/admin/logout">
                  <input type="hidden" name="csrfToken" value="\(csrfToken)">
                  <button class="logout-button" type="submit">Sign out</button>
                </form>
              </div>
            </details>
          </div>
        </header>
        """)
    }

    private func link(title: String, href: String, active: Bool) -> String {
        let activeClass = active ? " active" : ""
        return #"<a class="nav-link-item\#(activeClass)" href="\#(href)">\#(title)</a>"#
    }

    private func menuLink(title: String, href: String, active: Bool) -> String {
        let activeClass = active ? #" class="active""# : ""
        return #"<a\#(activeClass) href="\#(href)">\#(title)</a>"#
    }
}
