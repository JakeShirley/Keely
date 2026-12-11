import Foundation
import TextEngine

// Compiles the dictionary TSVs into the memory-mapped KLX1 file shipped in the
// app bundle, so the keyboard never compiles on device.
// Usage: klx-compile <words.tsv> <bigrams.tsv> <out.klx>
let args = CommandLine.arguments
guard args.count == 4 else {
    FileHandle.standardError.write(Data("usage: klx-compile <words.tsv> <bigrams.tsv> <out.klx>\n".utf8))
    exit(2)
}
do {
    let words = try Data(contentsOf: URL(fileURLWithPath: args[1]))
    let bigrams = try Data(contentsOf: URL(fileURLWithPath: args[2]))
    let out = LexiconBuilder.build(wordsTSV: words, bigramsTSV: bigrams)
    _ = try Lexicon(data: out as NSData) // validate
    try out.write(to: URL(fileURLWithPath: args[3]), options: .atomic)
    print("wrote \(args[3]) (\(out.count) bytes)")
} catch {
    FileHandle.standardError.write(Data("klx-compile: \(error)\n".utf8))
    exit(1)
}
