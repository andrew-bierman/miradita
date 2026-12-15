// Reject launch screens, the simulator home screen and non-demo dashboards.
import Vision

for path in CommandLine.arguments.dropFirst() {
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(url: URL(fileURLWithPath: path)).perform([request])
    let text = (request.results ?? []).compactMap {
        $0.topCandidates(1).first?.string.uppercased()
    }.joined(separator: " ")
    guard !text.contains("RESTORE"), !text.contains("CONNECTION SETTINGS"),
          text.contains("DEMO DATA"), text.contains("CPU"), text.contains("DISK") else {
        FileHandle.standardError.write(Data("Expected a loaded demo dashboard in \(path)\n".utf8))
        exit(1)
    }
}
