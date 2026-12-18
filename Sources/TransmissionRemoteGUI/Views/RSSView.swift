import SwiftUI
import TransmissionKit

/// RSS auto-downloader manager: master switch, watched feeds, download rules,
/// and a manual "check now" button.
struct RSSView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var newFeedName = ""
    @State private var newFeedURL = ""
    @State private var newRule = ""

    var body: some View {
        @Bindable var rss = model.rss
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(loc("RSS auto-downloader")).font(.title2.bold())
                Spacer()
                Button(loc("Done")) { dismiss() }.keyboardShortcut(.defaultAction)
            }

            Toggle(loc("Enable automatic downloading"), isOn: $rss.enabled)
                .toggleStyle(.switch)

            // MARK: Feeds
            GroupBox(loc("Feeds")) {
                VStack(alignment: .leading, spacing: 6) {
                    if rss.feeds.isEmpty {
                        Text(loc("No feeds. Add one below.")).foregroundStyle(.secondary).font(.callout)
                    }
                    ForEach($rss.feeds) { $feed in
                        HStack {
                            Toggle("", isOn: $feed.enabled).labelsHidden()
                            VStack(alignment: .leading, spacing: 1) {
                                Text(feed.name).lineLimit(1)
                                Text(feed.url).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button { rss.feeds.removeAll { $0.id == feed.id } } label: {
                                Image(systemName: "trash")
                            }.buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack {
                        TextField(loc("Name"), text: $newFeedName).frame(width: 120)
                        TextField(loc("Feed URL"), text: $newFeedURL)
                        Button(loc("Add (button)")) {
                            let n = newFeedName.trimmingCharacters(in: .whitespaces)
                            let u = newFeedURL.trimmingCharacters(in: .whitespaces)
                            guard !u.isEmpty else { return }
                            rss.feeds.append(RSSFeed(name: n.isEmpty ? u : n, url: u))
                            newFeedName = ""; newFeedURL = ""
                        }.disabled(newFeedURL.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }.padding(6)
            }

            // MARK: Rules
            GroupBox(loc("Rules (title filter)")) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(loc("If an item's title matches an active rule, it's downloaded automatically. Plain text = contains; /pattern/ = regex.")).font(.caption).foregroundStyle(.secondary)
                    ForEach($rss.rules) { $rule in
                        HStack {
                            Toggle("", isOn: $rule.enabled).labelsHidden()
                            Text(rule.pattern).font(.callout.monospaced())
                            Spacer()
                            Button { rss.rules.removeAll { $0.id == rule.id } } label: {
                                Image(systemName: "trash")
                            }.buttonStyle(.plain).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack {
                        TextField(loc("New rule (e.g. 1080p or /S0[12]E../)"), text: $newRule)
                        Button(loc("Add (button)")) {
                            let p = newRule.trimmingCharacters(in: .whitespaces)
                            guard !p.isEmpty else { return }
                            rss.rules.append(RSSRule(pattern: p))
                            newRule = ""
                        }.disabled(newRule.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }.padding(6)
            }

            HStack {
                Button(loc("Check now")) { Task { await model.rssPoll() } }
                    .disabled(!model.isConnected || !rss.enabled)
                Spacer()
                Text(loc("Checks every 15 minutes")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: 540, height: 580)
    }
}
