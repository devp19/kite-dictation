import AVFoundation
import Speech

/// Runs sound files through Apple's recogniser, as fast as it goes, without playing anything.
/// hear <list>: lines of "<key> TAB <file>" become "<key> TAB <text> TAB <words it was unsure of>".
@main struct Hear {
    static func main() async throws {
        let locale = Locale(identifier: "en-US")
        let lines = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n")
        for line in lines {
            let f = line.split(separator: "\t").map(String.init)
            let ears = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.transcriptionConfidence])
            let analyzer = SpeechAnalyzer(modules: [ears], options: .init(priority: .userInitiated, modelRetention: .processLifetime))
            let reading = Task {
                var text = "", unsure: [String] = []
                for try await r in ears.results where r.isFinal {
                    text += String(r.text.characters)
                    for run in r.text.runs {
                        guard let c = run.transcriptionConfidence, c < 0.5 else { continue }
                        unsure += String(r.text[run.range].characters).split(separator: " ").map(String.init)
                    }
                }
                return (text, unsure)
            }
            try await analyzer.start(inputAudioFile: AVAudioFile(forReading: URL(fileURLWithPath: f[1])), finishAfterFile: true)
            let (text, unsure) = try await reading.value
            print("\(f[0])\t\(text.trimmingCharacters(in: .whitespaces))\t\(unsure.joined(separator: " "))")
        }
    }
}
