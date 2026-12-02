import UIKit

/// 한글 말풍선을 128x16 흑백 XBM으로 그려 전송 명령으로 변환
enum OLED {
    static let width = 128, height = 16
    private static let attrs: [NSAttributedString.Key: Any] = [
        .font: UIFont.systemFont(ofSize: 13, weight: .medium),
        .foregroundColor: UIColor.white
    ]

    /// 화면 폭에 맞게 최대 3쪽으로 나눔
    static func pages(_ text: String) -> [String] {
        var pages: [String] = []
        var line = ""
        for ch in text.replacingOccurrences(of: "\n", with: " ") {
            let next = line + String(ch)
            if (next as NSString).size(withAttributes: attrs).width > CGFloat(width) && !line.isEmpty {
                pages.append(line)
                line = ch == " " ? "" : String(ch)
            } else {
                line = next
            }
        }
        if !line.isEmpty { pages.append(line) }
        return Array(pages.prefix(3))
    }

    static func commands(_ text: String) -> [String] {
        var gray = [UInt8](repeating: 0, count: width * height)
        gray.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            (text as NSString).draw(at: .zero, withAttributes: attrs)
            UIGraphicsPopContext()
        }
        var bytes = [UInt8](repeating: 0, count: width * height / 8)
        for y in 0..<height {
            for x in 0..<width where gray[y * width + x] > 100 {
                bytes[y * 16 + x / 8] |= 1 << UInt8(x % 8)
            }
        }
        let chunks = (0..<16).map { i in
            String(format: "!B%02d", i) + bytes[i * 16..<i * 16 + 16].map { String(format: "%02x", $0) }.joined()
        }
        return chunks + ["!S"]
    }
}
