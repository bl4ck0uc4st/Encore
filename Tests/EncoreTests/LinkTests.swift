import Foundation
import Testing
@testable import Encore

struct LinkTests {
    @Test func readsYouTubeAddresses() {
        #expect(LinkParser.first(in: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s") == .video(id: "dQw4w9WgXcQ", list: nil, music: false))
        #expect(LinkParser.first(in: "youtu.be/dQw4w9WgXcQ?si=abc") == .video(id: "dQw4w9WgXcQ", list: nil, music: false))
        #expect(LinkParser.first(in: "https://youtube.com/shorts/dQw4w9WgXcQ") == .video(id: "dQw4w9WgXcQ", list: nil, music: false))
        #expect(LinkParser.first(in: "https://music.youtube.com/watch?v=dQw4w9WgXcQ&list=RDAMVM1") == .video(id: "dQw4w9WgXcQ", list: nil, music: true))
        #expect(LinkParser.first(in: "https://www.youtube.com/playlist?list=PL1234567890") == .playlist(id: "PL1234567890"))
        #expect(LinkParser.first(in: "https://www.youtube.com/watch?v=dQw4w9WgXcQ&list=PL1234567890") == .video(id: "dQw4w9WgXcQ", list: "PL1234567890", music: false))
    }
}
