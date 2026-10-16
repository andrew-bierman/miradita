import AppKit

// Original geometric artwork: reproducible paths, not a modification of concept rasters.
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let fm = FileManager.default
let info: [String: Any] = ["author": "xcode", "version": 1]
func manifest(_ dir: URL, _ value: [String: Any]) throws {
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]).write(to: dir.appendingPathComponent("Contents.json"))
}
func render(_ url: URL, _ w: Int, _ h: Int, layer: String = "all", mac: Bool = false) throws {
    let opaque = !mac && (layer == "all" || layer == "background")
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast).rawValue)!
    c.clear(CGRect(x: 0, y: 0, width: w, height: h))
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: CGFloat(w)/1024, y: -CGFloat(h)/1024)
    func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { c.setFillColor(CGColor(red:r, green:g, blue:b, alpha:1)) }
    func ellipse(_ x: CGFloat,_ y: CGFloat,_ a: CGFloat,_ b: CGFloat) { c.fillEllipse(in: CGRect(x:x,y:y,width:a,height:b)) }
    if layer == "all" || layer == "background" {
        color(0.96,0.95,0.91)
        if mac { c.addPath(CGPath(roundedRect:CGRect(x:88,y:88,width:848,height:848),cornerWidth:190,cornerHeight:190,transform:nil)); c.fillPath() }
        else { c.fill(CGRect(x:0,y:0,width:1024,height:1024)) }
    }
    // Keep the mark circular and in a generous safe region on landscape TV canvases.
    let markScale: CGFloat = mac ? 0.82 : 1
    c.translateBy(x:512,y:512)
    c.scaleBy(x:markScale * min(1, CGFloat(h)/CGFloat(w)),y:markScale)
    c.translateBy(x:-512,y:-512)
    if layer == "all" || layer == "perch" {
        color(0.13,0.20,0.28)
        c.addPath(CGPath(roundedRect:CGRect(x:232,y:704,width:560,height:32),cornerWidth:16,cornerHeight:16,transform:nil)); c.fillPath()
        for x: CGFloat in [376,488,600] { ellipse(x,776,48,48) }
    }
    if layer == "all" || layer == "bird" {
        color(0.13,0.20,0.28)
        c.fill(CGRect(x:482,y:642,width:20,height:66)); c.fill(CGRect(x:582,y:638,width:20,height:70))
        color(0.27,0.49,0.69)
        c.beginPath(); c.move(to:CGPoint(x:322,y:554)); c.addLine(to:CGPoint(x:220,y:534)); c.addQuadCurve(to:CGPoint(x:302,y:638),control:CGPoint(x:238,y:620)); c.closePath(); c.fillPath()
        ellipse(294,340,412,338); ellipse(474,240,280,300)
        color(0.18,0.37,0.55)
        c.beginPath(); c.move(to:CGPoint(x:330,y:506)); c.addCurve(to:CGPoint(x:570,y:478),control1:CGPoint(x:428,y:410),control2:CGPoint(x:526,y:409)); c.addCurve(to:CGPoint(x:330,y:506),control1:CGPoint(x:545,y:610),control2:CGPoint(x:372,y:620)); c.fillPath()
        color(0.13,0.20,0.28)
        c.beginPath(); c.move(to:CGPoint(x:728,y:436)); c.addLine(to:CGPoint(x:789,y:464)); c.addLine(to:CGPoint(x:731,y:488)); c.closePath(); c.fillPath()
        ellipse(655,365,35,35)
    }
    let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
    try bitmap.representation(using: .png, properties: [:])!.write(to:url)
}
try manifest(root,["info":info])
let mobile = root.appendingPathComponent("PerchMobile.appiconset")
try manifest(mobile,["info":info,"images":[["filename":"Perch-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"]]])
try render(mobile.appendingPathComponent("Perch-1024.png"),1024,1024)
let mac = root.appendingPathComponent("PerchMac.appiconset")
var macImages = [[String:Any]]()
try fm.createDirectory(at:mac,withIntermediateDirectories:true)
for size in [16,32,128,256,512] { for scale in [1,2] {
    let file = "Perch-\(size)@\(scale)x.png"
    macImages.append(["filename":file,"idiom":"mac","size":"\(size)x\(size)","scale":"\(scale)x"])
    try render(mac.appendingPathComponent(file),size*scale,size*scale,mac:true)
} }
try manifest(mac,["info":info,"images":macImages])
let tv = root.appendingPathComponent("PerchTV.brandassets")
var assets = [[String:Any]]()
for (name,width,height,scales) in [("App Icon",400,240,[1,2]),("App Store Icon",1280,768,[1])] {
    let stack = tv.appendingPathComponent(name+".imagestack")
    let layers = ["bird","perch","background"]
    try manifest(stack,["info":info,"layers":layers.map{["filename":$0+".imagestacklayer"]}])
    for layer in layers {
        let layerDir = stack.appendingPathComponent(layer+".imagestacklayer")
        try manifest(layerDir,["info":info])
        let set = layerDir.appendingPathComponent("Content.imageset")
        try fm.createDirectory(at:set,withIntermediateDirectories:true)
        var images = [[String:Any]]()
        for scale in scales {
            let file = "\(layer)@\(scale)x.png"
            try render(set.appendingPathComponent(file),width*scale,height*scale,layer:layer)
            images.append(["filename":file,"idiom":"tv","scale":"\(scale)x"])
        }
        try manifest(set,["info":info,"images":images])
    }
    assets.append(["filename":name+".imagestack","idiom":"tv","role":"primary-app-icon","size":"\(width)x\(height)"])
}
for (name,width,role) in [("Top Shelf",1920,"top-shelf-image"),("Top Shelf Wide",2320,"top-shelf-image-wide")] {
    let set = tv.appendingPathComponent(name+".imageset")
    try fm.createDirectory(at:set,withIntermediateDirectories:true)
    var images = [[String:Any]]()
    for scale in [1,2] {
        let file = "Perch@\(scale)x.png"
        try render(set.appendingPathComponent(file),width*scale,720*scale)
        images.append(["filename":file,"idiom":"tv","scale":"\(scale)x"])
    }
    try manifest(set,["info":info,"images":images])
    assets.append(["filename":name+".imageset","idiom":"tv","role":role,"size":"\(width)x720"])
}
try manifest(tv,["info":info,"assets":assets])
print("Generated original Perch artwork and all three platform catalogs.")
