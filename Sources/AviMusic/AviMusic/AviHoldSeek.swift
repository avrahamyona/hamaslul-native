import SwiftUI

// Port of the site's seek-hold.js onto the full player's previous/next buttons.
// A short tap is unchanged (previous/next song). Holding a button for 200 ms pauses the
// song and scrubs: 8x for the first 2 seconds of holding, then 16x. Releasing commits the
// position and resumes if the song was playing. Like the site, scrubbing is real seeks
// (there is no negative playbackRate on iOS), and if the song changes mid-hold the scrub
// stops instead of jumping the new song around.
struct AviHoldSeek: View {
    @EnvironmentObject var m: AviModel
    let direction: Double      // -1 backward, +1 forward
    let image: String          // "backward.fill" / "forward.fill"

    @State private var holding = false
    @State private var holdTask: Task<Void, Never>?
    @State private var wasPlaying = false
    @State private var startPos: Double = 0
    @State private var startedAt = Date()
    @State private var trackId = ""

    var body: some View {
        Image(systemName: image).font(.system(size: 30))
            .contentShape(Rectangle())
            .onTapGesture { direction < 0 ? m.previous() : m.next() }   // tap: exactly what the button always did
            .onLongPressGesture(minimumDuration: 0.2, perform: begin) { pressing in
                if !pressing { end() }
            }
    }

    private func begin() {
        guard let t = m.current else { return }
        holding = true
        trackId = t.id
        wasPlaying = m.isPlaying
        startPos = m.position
        startedAt = Date()
        if wasPlaying { m.toggle() }                 // seek-hold.js: media.pause() while scrubbing
        holdTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard holding, m.current?.id == trackId else { return }   // song changed mid-hold: stop, never scrub the new song
                let elapsed = Date().timeIntervalSince(startedAt)
                let distance = min(elapsed, 2) * 8 + max(0, elapsed - 2) * 16   // seek-hold.js: 8x, then 16x after 2 s
                let raw = startPos + direction * distance
                let limit = m.duration > 0 ? m.duration : Double(m.current?.dur ?? Int.max)
                let target = direction > 0 ? min(raw, max(0, limit - 0.05)) : max(0, raw)
                m.seek(target)
            }
        }
    }

    private func end() {
        guard holding else { return }
        holding = false
        holdTask?.cancel()
        holdTask = nil
        if wasPlaying, !m.isPlaying, m.current != nil { m.toggle() }   // seek-hold.js: release resumes if it was playing
    }
}
