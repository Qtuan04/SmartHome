export function normalizeVietnamese(text) {
  return text.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '')
    .replace(/đ/g, 'd').replace(/[^a-z0-9]+/g, ' ').trim();
}

const typos = new Map([
  ['nhietj do', 'nhiet do'], ['nhieet do', 'nhiet do'], ['nhiet ddo', 'nhiet do'],
  ['nhiet doj', 'nhiet do'], ['nhiet od', 'nhiet do'],
  ['do aam', 'do am'], ['doo am', 'do am'], ['do amr', 'do am'],
  ['anh sangs', 'anh sang'], ['hom quaa', 'hom qua'], ['hom naay', 'hom nay'],
  ['thangs truoc', 'thang truoc'], ['bay giof', 'bay gio'],
  ['quatj', 'quat'], ['quaat', 'quat'], ['qaut', 'quat'], ['deen', 'den'], ['denf', 'den'],
  ['khongg', 'khong'], ['ko', 'khong'], ['khoong', 'khong'], ['dangg', 'dang'],
  ['dungg', 'dung'], ['ddung', 'dung'],
  ['batj', 'bat'], ['baat', 'bat'], ['tatj', 'tat'], ['tawt', 'tat'],
]);
const typoPattern = new RegExp(`\\b(?:${[...typos.keys()].join('|')})\\b`, 'g');
const controlVerbs = new Set(['bat', 'tat']);

export function correctHomeTypos(text) {
  let correctedControlVerb = false;
  const corrected = text.replace(typoPattern, typo => {
    const word = typos.get(typo);
    if (controlVerbs.has(word)) correctedControlVerb = true;
    return word;
  });
  // Only resolve speech aliases in a home request, never as standalone words.
  const porchRequest = /\b(?:bat|mo|tat|kiem tra|trang thai|lich su)\b/.test(corrected) &&
    !/\b(?:giao thong|tin hieu|mau|xanh la|xanh duong|xanh lam|do xang|cay xang)\b/.test(corrected);
  const resolved = porchRequest
    ? corrected.replace(/\bden (?:ngoai )?(?:xanh|xang)\b/g, 'den san')
    : corrected;
  return { text: resolved, correctedControlVerb };
}

const examples = {
  control: [
    'bật đèn xanh', 'mở đèn xăng giúp tôi', 'tắt đèn ngoài xanh',
    'cho quạt mở nhẹ', 'chỉnh quạt mức trung bình', 'mở quạt mạnh',
    'bật quạt', 'tắt đèn sân', 'hãy mở đèn phòng', 'cho tôi tắt quạt',
    'làm ơn bật đèn chính lên', 'bạn bật quạt giúp mình nhé',
    'tắt hết đèn và quạt', 'mở quạt với đèn sân', 'nhờ bạn tắt đèn đi',
    'cho quạt chạy đi', 'ngừng quạt máy', 'làm ơn mở đèn ngoài sân lên',
    'giúp tôi tắt đèn trong nhà', 'bật lại quạt máy nhé',
    'nhờ mở đèn hiên lên giúp', 'tắt quạt điện hộ mình', 'hãy tắt ngay đèn sân',
    'phiền bạn bật đèn phòng giúp mình', 'tắt quạt với đèn chính giùm tôi',
    'mở cửa', 'đóng cửa chính', 'hãy mở cửa ra vào', 'đóng cửa giúp tôi',
    'hẹn giờ bật đèn sau 15 phút', 'tắt quạt sau 1 giờ', 'bật quạt sau 30 phút',
    'hẹn tắt đèn phòng sau 2 giờ 10 phút',
    'tôi về nhà rồi mở cửa đi', 'mình vừa về đến nhà rồi mở cửa giúp mình',
    'tôi về rồi mở cửa cho tôi', 'về rồi mở cửa chính giúp mình', 'đóng cửa lại cho tôi',
    'tôi vô nhà rồi đóng cửa', 'mình vào nhà rồi đóng cửa chính đi',
    '5 giây nữa bật đèn với quạt', 'sau 10 giây thì tắt quạt', 'một phút nữa bật đèn',
  ],
  live: [
    'nhà mình sao rồi bạn ơi', 'nhà mình thế nào rồi', 'trong nhà mình mấy độ rồi bạn',
    'bạn xem giúp mình nhà có nóng không', 'cho mình hỏi độ ẩm trong nhà với',
    'đèn ngoài sân còn bật không bạn', 'bạn ơi nhà mình có gì mới không',
    'nhiệt độ trong nhà bao nhiêu', 'độ ẩm hiện tại là bao nhiêu',
    'báo cáo tình trạng ngôi nhà', 'cho tôi xem dữ liệu trong nhà',
    'nhà mình hiện tại có nóng không', 'bây giờ trong phòng bao nhiêu độ',
    'cho mình biết độ ẩm trong phòng', 'đọc thông số cảm biến trong nhà',
    'nhiệt độ trong nhà bao nhiêu', 'độ ẩm hiện giờ', 'cảm biến khí gas có báo không',
    'quạt đang chạy không', 'đèn sân đang bật hay tắt', 'cửa mở hay đóng',
    'trạng thái hiện tại nhà như nào rồi', 'nhà mình giờ ra sao', 'tình trạng nhà hiện tại', 'có phát hiện lửa không', 'ánh sáng bao nhiêu lux',
    'độ ẩm lúc này là bao nhiêu', 'độ ẩm đang ở mức mấy phần trăm',
    'nhà hiện giờ bao nhiêu độ', 'môi trường hiện tại thế nào', 'nhà còn online không',
    'trong nhà có nóng không', 'cửa đóng kín chưa', 'đèn ngoài sân còn sáng không',
    'thông tin hiện tại của các thiết bị', 'kiểm tra tình trạng nhà giùm mình',
    'cửa ra vào đang đóng rồi chứ', 'phòng còn nóng không', 'ngoài hiên có đủ sáng không',
    'kiểm tra kết nối esp32', 'đèn sân còn sáng chứ', 'có cảnh báo rò gas lúc này không',
    'quạt hiện giờ đang chạy không', 'đèn phòng hiện giờ bật hay tắt', 'đèn sân hiện giờ thế nào',
    'cửa hiện giờ đang mở hay đóng', 'hiện giờ có phát hiện lửa không', 'khí gas hiện giờ có cảnh báo không',
    'trạng thái nhà của tôi hiện tại', 'nhà mình hiện giờ có an toàn không',
    'kiểm tra an ninh trong nhà', 'nhà có cảnh báo gì không',
  ],
  history: [
    'tuần qua ngày nào dùng quạt nhiều nhất', 'tháng qua ngày nào không bật đèn sân',
    'tháng này quạt thường chạy vào khung giờ nào', 'tuần này ngày nào dùng đèn ít nhất',
    'lịch sử cả nhà tuần trước', 'thống kê quạt năm ngoái', 'ánh sáng tháng này', 'báo cáo cả nhà năm 2025', 'lịch sử bật tắt đèn', 'quạt hôm qua chạy bao lâu', 'độ ẩm trung bình hôm nay',
    'nhiệt độ cao nhất tuần này', 'tháng này có bao nhiêu lần báo cháy',
    'hôm qua có ai mở cửa', 'xem nhật ký ra vào', 'báo cáo hoạt động tháng trước',
    'đèn sân bật bao nhiêu lần', 'thống kê cảm biến ngày 1 tháng 12',
    'quạt đã bật mấy lần hôm nay', 'xem dữ liệu các ngày trước',
    'tổng thời gian quạt hoạt động hôm qua', 'độ ẩm thấp nhất ngày hôm nay',
    'nhật ký cửa của ngày hôm qua', 'tổng hợp số lần cảnh báo gas tháng trước',
    'sáng nay quạt hoạt động được bao lâu', 'đối chiếu độ ẩm hôm qua với hôm nay',
    'xem số lần thẻ rfid được chấp nhận tuần trước',
    'quạt chạy tổng cộng bao lâu hôm kia', 'đối chiếu số lần đèn bật theo ngày',
  ],
  other: [
    'xin chào', 'bạn tên gì', 'kể chuyện cho tôi nghe', 'hai cộng ba bằng mấy',
    'viết thư cho tôi', 'bạn giúp được gì', 'hẹn gặp lại', 'bây giờ mấy giờ',
    'đừng tự ý làm gì', 'bật nhạc lên', 'tắt máy tính', 'hôm nay ăn gì',
    'thời tiết ngày mai ra sao', 'giúp mình giải bài tập', 'hôm nay bạn thế nào',
    'cám ơn đã giúp mình', 'tìm trên internet hướng dẫn trồng rau', 'tắt thông báo trên máy',
    'cách gấp máy bay giấy',
    'làm sao để học tốt môn lịch sử', 'chạy bộ hôm qua mệt quá', 'viết bài về quạt điện',
    'chào bạn buổi sáng', 'chúc bạn ngủ ngon', 'chúc bạn một ngày tốt lành',
  ],
};

function features(text) {
  const words = normalizeVietnamese(text).split(' ').filter(Boolean);
  return [...words, ...words.slice(1).map((word, index) => words[index] + ' ' + word)];
}

export function trainHomeIntents(samples = examples) {
  const vocabulary = new Set();
  const classes = Object.entries(samples).map(([label, sentences]) => {
    const counts = new Map();
    let total = 0;
    for (const sentence of sentences) {
      for (const token of features(sentence)) {
        vocabulary.add(token);
        counts.set(token, (counts.get(token) ?? 0) + 1);
        total++;
      }
    }
    return { label, counts, total };
  });
  return text => {
    const tokens = features(text).filter(token => vocabulary.has(token));
    if (!tokens.length) return 'other';
    return classes.map(({ label, counts, total }) => ({
      label,
      score: tokens.reduce((sum, token) =>
        sum + Math.log(((counts.get(token) ?? 0) + 1) / (total + vocabulary.size)), 0),
    })).sort((a, b) => b.score - a.score)[0].label;
  };
}

const classify = trainHomeIntents();
export const classifyHomeIntent = text => classify(correctHomeTypos(normalizeVietnamese(text)).text);
