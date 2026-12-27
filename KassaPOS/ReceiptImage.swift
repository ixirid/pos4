import CoreImage
import UIKit

/// Чек рисуется картинкой: кириллица и ₸ печатаются на любом принтере.
enum ReceiptImage {
    static func render(_ r: Receipt, settings s: Settings, logo: UIImage?) -> UIImage {
        let width = CGFloat(s.printer.width)
        let pad: CGFloat = 4
        let inner = width - pad * 2
        var blocks: [(height: CGFloat, draw: (CGFloat) -> Void)] = []

        let scale: CGFloat = [1, 1.15, 1.3][min(2, max(0, s.receiptSize))]
        func attr(_ size: CGFloat, _ bold: Bool, _ align: NSTextAlignment) -> [NSAttributedString.Key: Any] {
            let p = NSMutableParagraphStyle()
            p.alignment = align
            return [.font: UIFont.systemFont(ofSize: size * scale, weight: bold ? .bold : .medium),
                    .foregroundColor: UIColor.black, .paragraphStyle: p]
        }
        func measure(_ t: String, _ a: [NSAttributedString.Key: Any], _ w: CGFloat) -> CGFloat {
            ceil((t as NSString).boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude),
                options: .usesLineFragmentOrigin, attributes: a, context: nil).height)
        }
        func text(_ t: String, size: CGFloat = 22, bold: Bool = false, align: NSTextAlignment = .center) {
            guard !t.isEmpty else { return }
            let a = attr(size, bold, align)
            let h = measure(t, a, inner)
            blocks.append((h + 1, { y in (t as NSString).draw(in: CGRect(x: pad, y: y, width: inner, height: h), withAttributes: a) }))
        }
        func pair(_ left: String, _ right: String, size: CGFloat = 22, bold: Bool = false) {
            let la = attr(size, bold, .left), ra = attr(size, bold, .right)
            let rw = min(inner * 0.6, ceil((right as NSString).size(withAttributes: ra).width) + 2)
            let lw = inner - rw - 8
            let h = max(measure(left, la, lw), measure(right, ra, rw))
            blocks.append((h + 1, { y in
                (left as NSString).draw(in: CGRect(x: pad, y: y, width: lw, height: h), withAttributes: la)
                (right as NSString).draw(in: CGRect(x: width - pad - rw, y: y, width: rw, height: h), withAttributes: ra)
            }))
        }
        func line() {
            guard s.showLines else { return }
            blocks.append((8, { y in
                UIColor.black.setFill()
                var x = pad
                while x < width - pad { UIRectFill(CGRect(x: x, y: y + 3, width: 8, height: 2)); x += 14 }
            }))
        }
        func money(_ v: Decimal) -> String { "\(v.plain) \(s.currency)" }

        if s.showLogo, let logo, logo.size.width > 0 {
            if let mono = Raster.image(Raster.rows(from: logo, width: 120, dither: true), width: 120) {
                blocks.append((mono.size.height + 4, { y in mono.draw(at: CGPoint(x: (width - 120) / 2, y: y)) }))
            }
        }
        if s.showStoreName { text(s.storeName, size: 24, bold: true) }
        text([s.address, s.phone].filter { !$0.isEmpty }.joined(separator: ", "), size: 17)
        text(s.header, size: 17)
        if s.showNumber {
            pair("№ \(r.number)", r.date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits).hour().minute()
                .locale(Locale(identifier: "ru_RU"))), size: 17)
        }
        if r.refunded { text("ВОЗВРАТ", size: 24, bold: true) }
        if s.showCustomer && !r.customerName.isEmpty { text("Клиент: \(r.customerName)", size: 18, align: .left) }
        line()
        for l in r.lines {
            // одна позиция в строку; цену за штуку пишем только при количестве больше 1
            pair(l.qty > 1 && s.showUnitPrice ? "\(l.name) \(l.qty)×\(l.price.plain)" : l.qty > 1 ? "\(l.name) ×\(l.qty)" : l.name, l.total.plain, size: 20)
        }
        line()
        if r.discount > 0 || r.pointsUsed > 0 { pair("Подытог", r.subtotal.plain, size: 18) }
        if r.discount > 0 { pair("Скидка", "−" + r.discount.plain, size: 18) }
        if r.pointsUsed > 0 { pair("Баллами", "−" + r.pointsUsed.plain, size: 18) }
        pair("ИТОГО", money(r.total), size: 26, bold: true)
        if r.tax > 0 && s.showTax { pair((s.taxIncluded ? "в т.ч. " : "") + s.taxName, r.tax.plain, size: 17) }
        if !s.showPayment {
        } else if r.change > 0 {
            pair("\(r.payment) \(r.received.plain)", "сдача \(r.change.plain)", size: 18)
        } else {
            text(r.payment, size: 18, align: .left)
        }
        if s.showBonus && s.loyaltyOn && !r.customerName.isEmpty {
            pair("Баллы +\(r.pointsEarned.plain)", "баланс \(r.pointsBalance.plain)", size: 18)
        }
        if !r.note.isEmpty { text(r.note, size: 17) }
        text(s.footer, size: 18)
        if let code = qr(s.qrText) {
            blocks.append((code.size.height + 6, { y in code.draw(at: CGPoint(x: (width - code.size.width) / 2, y: y + 3)) }))
        }

        return draw(blocks, width: width, pad: pad)
    }

    private static func draw(_ blocks: [(height: CGFloat, draw: (CGFloat) -> Void)],
                             width: CGFloat, pad: CGFloat) -> UIImage {
        let height = blocks.reduce(pad * 2) { $0 + $1.height }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            var y = pad
            for b in blocks { b.draw(y); y += b.height }
        }
    }

    private static func qr(_ text: String) -> UIImage? {
        guard !text.isEmpty, let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        guard let out = filter.outputImage else { return nil }
        let k = max(1, floor(170 / out.extent.width))
        let big = out.transformed(by: CGAffineTransform(scaleX: k, y: k))
        guard let cg = CIContext().createCGImage(big, from: big.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// простой отчёт «название — значение»
    static func table(_ title: String, _ rows: [(String, String)], width: Int) -> UIImage {
        let w = CGFloat(width)
        func font(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
            [.font: UIFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: UIColor.black]
        }
        var blocks: [(height: CGFloat, draw: (CGFloat) -> Void)] = []
        blocks.append((34, { y in (title as NSString).draw(at: CGPoint(x: 4, y: y), withAttributes: font(26)) }))
        for row in rows {
            let valueWidth = (row.1 as NSString).size(withAttributes: font(19)).width
            blocks.append((25, { y in
                (row.0 as NSString).draw(in: CGRect(x: 4, y: y, width: w - valueWidth - 16, height: 24),
                                         withAttributes: font(19))
                (row.1 as NSString).draw(at: CGPoint(x: w - valueWidth - 4, y: y), withAttributes: font(19))
            }))
        }
        return draw(blocks, width: w, pad: 4)
    }

    /// PDF формата A4, чек шириной 80 мм по центру (для AirPrint и отправки)
    static func pdf(_ image: UIImage) -> Data {
        let w: CGFloat = 227, h = w * image.size.height / max(1, image.size.width)
        let page = CGRect(x: 0, y: 0, width: 595, height: max(842, h + 40))
        return UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            ctx.beginPage()
            image.draw(in: CGRect(x: (page.width - w) / 2, y: 20, width: w, height: h))
        }
    }
}

enum Raster {
    /// 1 бит на точку, старший бит слева, 1 = чёрный
    static func rows(from image: UIImage, width w: Int, dither: Bool) -> [Data] {
        guard image.size.width > 0, w % 8 == 0 else { return [] }
        let h = max(1, Int(image.size.height * CGFloat(w) / image.size.width))
        let size = CGSize(width: w, height: h)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        var gray = [UInt8](repeating: 255, count: w * h)
        let ok = gray.withUnsafeMutableBytes { buf -> Bool in
            guard let cg = scaled.cgImage,
                  let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(origin: .zero, size: size))
            return true
        }
        guard ok else { return [] }
        var px = gray.map { Int($0) }
        var result: [Data] = []
        for y in 0..<h {
            var row = [UInt8](repeating: 0, count: w / 8)
            for x in 0..<w {
                let i = y * w + x
                let new = px[i] < (dither ? 128 : 160) ? 0 : 255
                let e = dither ? px[i] - new : 0
                if new == 0 { row[x / 8] |= UInt8(0x80 >> (x % 8)) }
                if x + 1 < w { px[i + 1] += e * 7 / 16 }
                if y + 1 < h {
                    if x > 0 { px[i + w - 1] += e * 3 / 16 }
                    px[i + w] += e * 5 / 16
                    if x + 1 < w { px[i + w + 1] += e / 16 }
                }
            }
            result.append(Data(row))
        }
        return result
    }

    static func image(_ rows: [Data], width: Int) -> UIImage? {
        guard !rows.isEmpty else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: rows.count), format: format).image { _ in
            UIColor.black.setFill()
            for (y, row) in rows.enumerated() {
                let bytes = [UInt8](row)
                for x in 0..<width where bytes[x / 8] & UInt8(0x80 >> (x % 8)) != 0 {
                    UIRectFill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }
}
