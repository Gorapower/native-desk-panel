import DeskPanelKit
import SwiftUI

// Widget registry for S11 — phone-fetched web widgets and Custom HTML.
// Owned by S11: only that slice edits this file. Its views go in App/Sources/Widgets/Web/ and App/Sources/Widgets/CustomHTML/.
// Types this slice owns (13, from `WidgetCatalog`; `WidgetRegistryTests` rejects any other):
//   `stocks`, `guba`, `html`, `feeds`, `hackernews`, `exchange`, `crypto`, `image`, `weather`, `forecast`
//   `sun`, `air`, `moon`

extension WidgetRegistryGroup {
    static let webWidgets = WidgetRegistryGroup(slice: .s11, entries: [
        WidgetRegistration("stocks") { context in StocksWidget(context: context) },
        WidgetRegistration("guba") { context in GubaWidget(context: context) },
        // draws its own card unless `transparent` is on
        WidgetRegistration("html", bare: true) { context in CustomHTMLWidget(context: context) },
        WidgetRegistration("feeds") { context in FeedsWidget(context: context) },
        WidgetRegistration("hackernews") { context in HackerNewsWidget(context: context) },
        WidgetRegistration("exchange") { context in ExchangeWidget(context: context) },
        WidgetRegistration("crypto") { context in CryptoWidget(context: context) },
        WidgetRegistration("image") { context in WebImageWidget(context: context) },
        WidgetRegistration("weather") { context in WeatherWidget(context: context) },
        WidgetRegistration("forecast") { context in ForecastWidget(context: context) },
        WidgetRegistration("sun") { context in SunWidget(context: context) },
        WidgetRegistration("air") { context in AirQualityWidget(context: context) },
        WidgetRegistration("moon") { context in MoonWidget(context: context) },
    ])
}
