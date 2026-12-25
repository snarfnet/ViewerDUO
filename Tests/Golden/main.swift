import Foundation

// Writes down what the iPhone app's own code makes of a turning page and of a text, for the Android app to be held to.
// scripts/golden.sh runs it and puts the records where the Kotlin tests read them.

let what = CommandLine.arguments.dropFirst().first ?? ""
let record = what == "curl" ? goldenCurl() : what == "text" ? goldenText() : ""
if record.isEmpty { FileHandle.standardError.write(Data("usage: golden curl|text\n".utf8)); exit(2) }
FileHandle.standardOutput.write(Data(record.utf8))
