import SwiftUI
import AppKit

extension Color {
    init(_ v: Int) { self.init(.sRGB, red: Double((v>>16)&255)/255, green:Double((v>>8)&255)/255,blue:Double(v&255)/255,opacity:1) }
    static let ink = Color(0x0b1525)
    static let aqua = Color(0x6fe6ed)
    static let pale = Color(0xeaf2ff)
    static let soft = Color(0xa6b9d1)
}
struct Card: ButtonStyle {
    let selected: Bool
    @State private var over = false
    func makeBody(configuration: Configuration) -> some View {
        let body = RoundedRectangle(cornerRadius:14,style:.continuous)
        return configuration.label
            .foregroundStyle(selected ? Color.aqua : Color.pale)
            .background(body.fill(selected ? Color(0x123342) : Color(over ? 0x203249 : 0x152337)))
            .overlay(body.strokeBorder(selected ? Color.aqua.opacity(0.82) : Color.white.opacity(over ? 0.24 : 0.09),lineWidth:selected ? 1.35 : 1))
            .contentShape(body)
            .onHover { over = $0 }
            .scaleEffect(configuration.isPressed ? 0.97:1)
            .animation(.easeOut(duration:0.15), value:configuration.isPressed)
            .animation(.easeOut(duration:0.16), value:selected)
    }
}
struct Action: ButtonStyle {
    let running: Bool
    @State private var over = false
    func makeBody(configuration: Configuration) -> some View {
        let colors = running ? [Color(0xffd4b4),Color(0xffad94)] : [Color(0x88f4e5),Color(0x63d3ff)]
        let rect = RoundedRectangle(cornerRadius:16,style:.continuous)
        return configuration.label
            .foregroundStyle(Color(0x062033))
            .background(rect.fill(LinearGradient(colors:colors,startPoint:.topLeading,endPoint:.bottomTrailing)))
            .overlay(rect.strokeBorder(Color.white.opacity(0.38)))
            .shadow(color:colors[1].opacity(0.13),radius:12,x:0,y:4)
            .contentShape(rect)
            .brightness(over ? 0.055 : 0)
            .onHover { over = $0 }
            .scaleEffect(configuration.isPressed ? 0.981:1)
            .animation(.easeOut(duration:0.13),value:configuration.isPressed)
    }
}

struct Home: View {
    @ObservedObject var s: Session
    static let width: CGFloat = 510
    static let height: CGFloat = 642
    static let bay: NSImage = {
        guard let url = Bundle.main.url(forResource:"Bay",withExtension:"png"),
              let image = NSImage(contentsOf:url) else { return NSImage(size:NSSize(width:510,height:232)) }
        return image
    }()
    var hero: some View {
        ZStack(alignment:.topLeading) {
            Image(nsImage:Self.bay).resizable().frame(width:Self.width,height:232)
            LinearGradient(stops:[.init(color:.clear,location:0.69),.init(color:Color.ink,location:1)],startPoint:.top,endPoint:.bottom)
            HStack(spacing:6) {
                Image(systemName:"moon.stars.fill").foregroundStyle(Color(0xffdf9c)).font(.system(size:12))
                Text("LumaWake").font(.system(size:14,weight:.semibold,design:.rounded)).foregroundStyle(Color.pale)
            }.frame(maxWidth:.infinity).padding(.top,13)
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:8) {
                    let dot = s.phase == .active ? Color.aqua : s.phase == .idle ? Color(0xb3c6de):Color(0xffce89)
                    Circle().fill(dot).frame(width:7,height:7).shadow(color:dot,radius:5)
                    Text(s.status).font(.system(size:14,weight:.medium)).foregroundStyle(s.phase == .active ? Color.aqua:Color(0xc1d1e6))
                }.padding(.leading,2)
                Text(s.clock)
                    .font(.system(size:49,weight:.semibold,design:.rounded)).monospacedDigit()
                    .foregroundStyle(Color.white).tracking(-1.0)
                    .lineLimit(1).minimumScaleFactor(0.75).frame(width:279,height:65,alignment:.leading)
                    .accessibilityLabel(L10n.time.format(s.clock))
                 Menu {
                    ForEach(s.options,id:\.0) { entry in
                        Button {
                            s.chooseDuration(entry.0)
                        } label: {
                            if s.duration == entry.0 { Label(entry.1,systemImage:"checkmark") }
                            else { Text(entry.1) }
                        }
                    }
                } label: {
                    Label(s.durationTitle,systemImage:s.duration == 0 ? "infinity" : "clock")
                 }.menuStyle(.borderlessButton).menuIndicator(.visible).fixedSize()
                  .font(.system(size:13,weight:.medium))
                  .padding(.horizontal,9).frame(height:32)
                  .background(Capsule().fill(Color.white.opacity(0.10)))
                  .overlay(Capsule().strokeBorder(Color.white.opacity(0.16)).allowsHitTesting(false))
                  .disabled(s.phase != .idle).help(L10n.duration.text)
                  .padding(.top,6)
            }.padding(.top,64).padding(.leading,27)
        }.frame(width:Self.width,height:232)
    }
    func lidButton(_ closed: Bool) -> some View {
        let selected = s.closedAllowed == closed
        return Button {
            s.message = nil
            s.closedAllowed = closed
        } label: {
            HStack(spacing:9) {
                Image(systemName:closed ? "infinity" : "laptopcomputer").font(.system(size:18,weight:.medium)).frame(width:23)
                Text(closed ? L10n.always.text : L10n.openLid.text).font(.system(size:14,weight:.medium))
                    .lineLimit(1).minimumScaleFactor(0.80)
                Spacer(minLength:0)
                Image(systemName:selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size:16)).foregroundStyle(selected ? Color.aqua : Color(0x50617a))
            }.padding(.horizontal,14).frame(maxWidth:.infinity).frame(height:53)
        }
        .buttonStyle(Card(selected:selected)).disabled(s.phase != .idle)
        .accessibilityAddTraits(selected ? .isSelected:[])
    }
    func displayButton(_ display: DisplayMode) -> some View {
        let selected = s.display == display
        return Button {
            s.selectDisplay(display)
        } label: {
            VStack(spacing:9) {
                Image(systemName:display.icon).font(.system(size:22,weight:.medium))
                    .foregroundStyle(selected ? Color.aqua : Color(0xc1cfe3)).frame(height:25)
                Text(display.title).font(.system(size:14,weight:.medium))
                    .lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal,5)
            }.frame(maxWidth:.infinity).frame(height:78)
        }.buttonStyle(Card(selected:selected)).disabled(s.isBusy)
        .accessibilityAddTraits(selected ? .isSelected:[]).help(display.hint)
    }
    var body: some View {
        VStack(spacing:0) {
            hero
            VStack(alignment:.leading,spacing:0) {
                Text(L10n.mode.text).font(.system(size:17,weight:.semibold))
                HStack(spacing:11) { lidButton(false); lidButton(true) }.padding(.top,12)
                HStack(spacing:6) {
                    if s.closedAllowed { Image(systemName:"lock").font(.system(size:12)) }
                    Text(s.closedAllowed ? L10n.alwaysHint.text : L10n.openHint.text)
                }.font(.system(size:13)).foregroundStyle(s.closedAllowed ? Color(0xffd59c):Color.soft)
                    .lineLimit(2).minimumScaleFactor(0.92).fixedSize(horizontal:false,vertical:true).frame(minHeight:18,alignment:.leading).padding(.top,9)
                Text(L10n.display.text).font(.system(size:17,weight:.semibold)).padding(.top,23)
                HStack(spacing:11) {
                    ForEach(DisplayMode.allCases, id:\.self) { item in displayButton(item) }
                }.padding(.top,12)
                Text(s.display.hint).font(.system(size:13)).foregroundStyle(Color.soft)
                    .lineLimit(2).minimumScaleFactor(0.92).fixedSize(horizontal:false,vertical:true).frame(minHeight:18,alignment:.leading).padding(.top,9)
                Spacer(minLength:10)
                Button { s.toggle() } label: {
                    HStack(spacing:10) {
                        if s.isBusy { ProgressView().controlSize(.small) }
                        else { Image(systemName:s.running ? "stop.fill":"play.fill").font(.system(size:15,weight:.bold)) }
                        Text(s.isBusy ? s.status : s.running ? L10n.stop.text : L10n.start.text)
                            .font(.system(size:17,weight:.semibold))
                    }.frame(maxWidth:.infinity).frame(height:54)
                }.buttonStyle(Action(running:s.running)).disabled(s.isBusy).keyboardShortcut(.return,modifiers:[])
            }.padding(.horizontal,26).padding(.bottom,25)
        }.frame(width:Self.width,height:Self.height)
        .background(Color.ink).foregroundStyle(Color.pale)
        .preferredColorScheme(.dark)
        .alert("LumaWake",isPresented:Binding(get:{s.message != nil}, set:{if !$0 {s.message=nil}})) {
            Button(L10n.ok.text,role:.cancel) { s.message=nil }
        } message:{ Text(s.message ?? "") }
    }
}
