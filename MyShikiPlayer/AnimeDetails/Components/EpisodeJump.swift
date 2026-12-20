import SwiftUI

struct EpisodeJump: Equatable {
  // Submitting the same number again must scroll back to it.
  let id = UUID()
  let episode: Int

  init?(_ text: String, count: Int) {
    let digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard digits.allSatisfy(\.isNumber), let number = Int(digits), number > 0, number <= count else { return nil }

    episode = number
  }

  func chunk(size: Int) -> Int {
    (episode - 1) / size
  }
}

struct EpisodeJumpField: View {
  let count: Int
  @Binding var jump: EpisodeJump?
  @State private var text = ""
  @State private var invalid = false

  var body: some View {
    TextField("К серии…", text: $text)
      .frame(width: 88)
      .accessibilityIdentifier("episode.jump")
      .accessibilityLabel("Перейти к серии")
      .help("Введите номер от 1 до \(count) и нажмите Enter")
      .onChange(of: text) { invalid = false }
      .onSubmit {
        guard let target = EpisodeJump(text, count: count) else {
          invalid = true
          return
        }

        jump = target
        text = ""
      }
      .popover(isPresented: $invalid, arrowEdge: .bottom) {
        Text("Введите номер серии от 1 до \(String(count))")
          .padding(12)
          .accessibilityIdentifier("episode.jump.error")
      }
  }
}

extension View {
  func episodeTarget(_ episode: Int, jump: EpisodeJump?, color: Color) -> some View {
    let highlighted = jump?.episode == episode
    return overlay {
      if highlighted {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
          .strokeBorder(color, lineWidth: 2)
          .allowsHitTesting(false)
      }
    }
    .accessibilityAddTraits(highlighted ? .isSelected : [])
    .id("episode.target.\(episode)")
  }
}
