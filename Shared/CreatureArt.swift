import SwiftUI

func creatureAsset(_ id: Int) -> String {
    (0..<24).contains(id) ? "Creature\(id)" : "Diver"
}

struct CreatureView: View {
    let species: Int
    var silhouette = false

    var body: some View {
        Art.image(creatureAsset(species))
            .renderingMode(silhouette ? .template : .original)
            .resizable()
            .scaledToFit()
            .foregroundStyle(Color.abyss.opacity(0.56))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: creatureName(species)))
            .accessibilityAddTraits(.isImage)
    }
}

func creatureName(_ id: Int) -> String {
    switch id {
    case 0: return L("橘子小丑鱼")
    case 1: return L("蓝莓倒吊")
    case 2: return L("薄荷海龟")
    case 3: return L("桃桃水母")
    case 4: return L("柠檬河豚")
    case 5: return L("蜜糖海马")
    case 6: return L("樱花虾")
    case 7: return L("葡萄小章鱼")
    case 8: return L("流霞金鱼")
    case 9: return L("钢琴神仙鱼")
    case 10: return L("月牙鳐")
    case 11: return L("棉花六角恐龙")
    case 12: return L("燕尾企鹅")
    case 13: return L("星点鲸鲨")
    case 14: return L("草莓蟹")
    case 15: return L("雪团海兔")
    case 16: return L("杏仁海星")
    case 17: return L("翡翠叶海龙")
    case 18: return L("晴空海豚")
    case 19: return L("珍珠贝")
    case 20: return L("极光独角鲸")
    case 21: return L("银河锦鲤")
    case 22: return L("迎春福鲤")
    case 23: return L("雪夜海豹")
    default: return L("小潜水员")
    }
}

func creatureDescription(_ id: Int) -> String {
    switch id {
    case 0: return L("海葵是它的家，白围巾是它的招牌。")
    case 1: return L("转个身，亮出一把柠檬黄的小扇子。")
    case 2: return L("背着一座小岛，不慌不忙去旅行。")
    case 3: return L("一把会呼吸的小伞，喜欢顺着水流散步。")
    case 4: return L("鼓起脸颊时，很像一盏小夜灯。")
    case 5: return L("卷卷的尾巴，刚好能勾住一根水草。")
    case 6: return L("触须一抖，像有一片樱花落进水里。")
    case 7: return L("八只手一起挥，专门给新邻居打招呼。")
    case 8: return L("尾鳍铺开，像把落日留在了水里。")
    case 9: return L("穿着黑白琴键，游过珊瑚间的音乐厅。")
    case 10: return L("一扇翅膀，沙地上就多了一道月影。")
    case 11: return L("脸旁六朵小羽毛，随水轻轻摇摆。")
    case 12: return L("穿着小礼服，入水就变成飞行家。")
    case 13: return L("背上藏着一张慢慢移动的星图。")
    case 14: return L("一对小钳子，最爱跟着气泡打拍子。")
    case 15: return L("长耳朵似的两根触角，在水里找香味。")
    case 16: return L("从沙地上抬头，等下一颗气泡经过。")
    case 17: return L("披满小叶子，躲进水草就很难找到了。")
    case 18: return L("轻轻一跃，带起一串银色的小泡泡。")
    case 19: return L("藏着一颗圆月亮，偶尔打开贝壳晒一晒。")
    case 20: return L("稀有访客，用螺旋长牙收集极光。")
    case 21: return L("稀有访客，尾巴一甩，星光就散开了。")
    case 22: return L("元旦来拜年，额头顶着一轮小太阳。")
    case 23: return L("圣诞来做客，红帽子里藏着雪花。")
    default: return ""
    }
}
