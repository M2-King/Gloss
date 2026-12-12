import SwiftUI

struct SettingsView: View {
    @AppStorage("appearance") private var appearance: Appearance = .system
    @AppStorage(Speaker.voiceKey) private var voice: Voice = .uk
    @AppStorage(Speaker.rateKey) private var rate: Double = Speaker.defaultRate
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Pronunciation") {
                    Picker("Default voice", selection: $voice) {
                        ForEach(Voice.allCases) { Text($0.title).tag($0) }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Speech rate")
                            Spacer()
                            Button("Try it") { Speaker.shared.speak("ephemeral", voice: voice) }
                                .buttonStyle(.borderless)
                        }
                        Slider(value: $rate, in: 0.3...0.6) {
                            Text("Speech rate")
                        } minimumValueLabel: {
                            Text("Slower").font(.footnote).foregroundStyle(.secondary)
                        } maximumValueLabel: {
                            Text("Faster").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Section {
                    LabeledContent("Text size", value: "Follows system")
                } footer: {
                    Text("Gloss uses the text size you choose in the Settings app, under Display & Brightness › Text Size.")
                }

                Section {
                    NavigationLink("About & licences") { AboutView() }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct AboutView: View {
    @Environment(\.dictionary) private var dictionary
    #if GLOSS_TEST_TOOLS
    @Environment(ExplainService.self) private var explain
    @State private var copied = false
    #endif

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: appVersion)
                LabeledContent("Dictionary", value: dictionary.meta("version") ?? "?")
                LabeledContent("Words", value: (dictionary.meta("entries").flatMap(Int.init) ?? 0)
                    .formatted(.number.locale(Locale(identifier: "en_US"))))
            } footer: {
                Text("Gloss works fully offline. It has no account, no analytics and makes no network requests.")
            }

            Section("Sources and licences") {
                Text(dictionary.meta("attribution") ?? "")
                    .font(.callout)
                LicenceRow(name: "Wiktionary (English and Simple English)", detail: "via kaikki.org / Wiktextract", licence: "CC BY-SA 4.0")
                LicenceRow(name: "Open English WordNet", detail: "synonyms and opposites", licence: "CC BY 4.0")
                LicenceRow(name: "Tatoeba", detail: "example sentences", licence: "CC BY 2.0 FR")
                LicenceRow(name: "CMU Pronouncing Dictionary", detail: "some US pronunciations", licence: "BSD")
                LicenceRow(name: "wordfreq", detail: "word frequency", licence: "CC BY-SA 4.0")
                LicenceRow(name: "GRDB.swift", detail: "database library", licence: "MIT")
            }

            #if GLOSS_TEST_TOOLS
            testTools
            #endif

            Section {
                Text("The word list is shared under the Creative Commons Attribution-ShareAlike 4.0 licence. You may copy and adapt it if you give credit and share your changes under the same licence.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("About & licences")
        .navigationBarTitleDisplayMode(.inline)
    }

    #if GLOSS_TEST_TOOLS
    /// Test builds only (flag GLOSS_TEST_TOOLS in project.yml, removed before
    /// v0.1.0): copies Apple Intelligence's recent answers to paste back.
    private var testTools: some View {
        Section {
            LabeledContent("Apple Intelligence", value: explain.availabilityText)
            Button(copied ? "Copied" : "Copy last answers (\(explain.log.count))") {
                UIPasteboard.general.string = explain.copyText
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copied = false
                }
            }
        } header: {
            Text("Test build")
        } footer: {
            Text("Copies the phrase meanings written since Gloss started, with the prompts and checks. Only in test builds.")
        }
    }
    #endif
}

private struct LicenceRow: View {
    let name: String
    let detail: String
    let licence: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text(licence).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
