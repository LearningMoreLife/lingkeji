import '../models/divination_pack.dart';

const String kGuanyinPackId = 'guanyin';
const String kWenshuPackId = 'wenshu';
const String kGuandiPackId = 'guandi';

const String kGuanyinLingyanEditionId = 'lingyan';
const String kGuanyinHuazangEditionId = 'huazang';
const String kGuanyinHonghuasheEditionId = 'honghuashe';
const String kGuanyinDefaultEditionId = kGuanyinHonghuasheEditionId;

/// 观音灵课：灵岩山寺流通版（可切换）。
const PackEdition kGuanyinLingyanEdition = PackEdition(
  id: kGuanyinLingyanEditionId,
  label: '灵岩山寺流通版',
  assetPath: 'assets/data/guanyin_lingke_lingyan.json',
  sourceLabel: '灵岩山寺流通版《观世音菩萨感应灵课》',
);

/// 观音灵课：华藏净宗学会版（可切换）。
const PackEdition kGuanyinHuazangEdition = PackEdition(
  id: kGuanyinHuazangEditionId,
  label: '华藏净宗学会版',
  assetPath: 'assets/data/guanyin_lingke_huazang.json',
  sourceLabel: '华藏净宗学会《观世音菩萨感应灵课》',
);

/// 观音灵课：弘化社藏版（默认，民国三十六年四月初版）。
const PackEdition kGuanyinHonghuasheEdition = PackEdition(
  id: kGuanyinHonghuasheEditionId,
  label: '弘化社版',
  assetPath: 'assets/data/guanyin_lingke_honghuashe.json',
  sourceLabel: '弘化社《观世音菩萨感应灵课》（民国三十六年四月初版）',
);

/// 观音灵课：三十二课，五钱卦象。默认弘化社版，可切换灵岩山寺流通版与华藏净宗学会版。
const DivinationPack kGuanyinPack = DivinationPack(
  id: kGuanyinPackId,
  displayName: '观音灵课',
  glyph: '观',
  unit: '课',
  listLabel: '灵课',
  assetPath: 'assets/data/guanyin_lingke_honghuashe.json',
  edition: 'guanyin_lingke_32',
  inputType: PackInputType.fiveCoins,
  entryCount: 32,
  accentValue: 0xFF33636B,
  sourceLabel: '弘化社《观世音菩萨感应灵课》（民国三十六年四月初版）',
  measurementLabel: '求课时间',
  searchHint: '搜索卦名、偈语、释卦词',
  methodLabel: '五钱卦象',
  editions: <PackEdition>[
    kGuanyinLingyanEdition,
    kGuanyinHuazangEdition,
    kGuanyinHonghuasheEdition,
  ],
  defaultEditionId: kGuanyinDefaultEditionId,
);

/// 文殊占筮法（文殊卦）：全知麦彭仁波切著、索达吉堪布译。
/// 六字双骰（佛父、佛母各一次）组成 36 卦，全文待从正式底本导入。
const DivinationPack kWenshuPack = DivinationPack(
  id: kWenshuPackId,
  displayName: '文殊卦',
  glyph: '文',
  unit: '卦',
  listLabel: '卦',
  assetPath: 'assets/data/wenshu_gua.json',
  edition: 'wenshu_zhanshi_36',
  inputType: PackInputType.twoDice,
  entryCount: 36,
  accentValue: 0xFF8B6B2E,
  sample: false,
  sourceLabel: '麦彭仁波切《文殊占筮法》· 索达吉堪布译',
  measurementLabel: '求卦时间',
  searchHint: '搜索卦名、卦辞、分类占断',
  methodLabel: '双骰六字',
);

/// 关帝灵签：一百签，按签号录入。泉州通淮关岳庙《关圣灵签》。
const DivinationPack kGuandiPack = DivinationPack(
  id: kGuandiPackId,
  displayName: '关帝灵签',
  glyph: '关',
  unit: '签',
  listLabel: '签',
  assetPath: 'assets/data/guandi_lingqian.json',
  edition: 'guandi_lingqian_100',
  inputType: PackInputType.number,
  entryCount: 100,
  accentValue: 0xFFA6402F,
  sample: false,
  sourceLabel: '泉州通淮关岳庙《关圣灵签》（清光绪木刻本）',
  measurementLabel: '求签时间',
  searchHint: '搜索签题、签诗、释义、故事',
  methodLabel: '按签号',
);

/// 所有已登记的内容包，顺序即界面展示顺序。
const List<DivinationPack> kDivinationPacks = <DivinationPack>[
  kGuanyinPack,
  kWenshuPack,
  kGuandiPack,
];

DivinationPack packById(String id) {
  for (final DivinationPack pack in kDivinationPacks) {
    if (pack.id == id) return pack;
  }
  return kGuanyinPack;
}

List<String> get kAllPackIds =>
    kDivinationPacks.map((DivinationPack pack) => pack.id).toList();