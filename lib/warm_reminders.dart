import 'dart:math';
import 'package:material_ui/material_ui.dart';

import 'preferences.dart';

import 'weather.dart';
import 'words.dart';

enum ReminderGroup {
  morning,
  afternoon,
  evening,
  night,
  cold,
  hot,
  wet,
  fog,
  mild,
  sunny,
  cloudy,
  hello,
  thanks,
  care,
  checkin;

  static ReminderGroup time(DateTime now) => switch (now.hour) {
    < 5 || >= 22 => night,
    < 12 => morning,
    < 18 => afternoon,
    _ => evening,
  };

  static ReminderGroup weather(WeatherReading data) {
    if (data.sky.wet || data.sky == Sky.snow) return wet;
    if (data.sky == Sky.fog || data.sky == Sky.haze) return fog;
    if (data.temperature < 20) return cold;
    if (data.temperature >= 28) return hot;
    if (data.sky == Sky.sunny || data.sky == Sky.mostlyClear) return sunny;
    if ([Sky.cloudy, Sky.overcast, Sky.partlyCloudy].contains(data.sky)) {
      return cloudy;
    }
    return mild;
  }

  static ReminderGroup? conversation(String phrase) {
    final text = phrase.toLowerCase().trim();
    if (RegExp(r'^(?:thanks|thank you|多謝|谢谢|謝謝|唔該|感謝|感谢)').hasMatch(text)) {
      return thanks;
    }
    if (RegExp(
      r'how are you|how.s it going|你好[吗嗎]|你[好近]唔好|你還好|你还好|最近[点點怎]|食咗飯|吃饭了吗|吃飯了嗎',
    ).hasMatch(text)) {
      return care;
    }
    if (RegExp(
      r'^(hi|hello|hey|good (morning|afternoon|evening)|你好|您好|哈囉|哈喽|早安|早晨|早上好|午安|晚上好)$',
    ).hasMatch(text)) {
      return hello;
    }
    return null;
  }

  String label(Words w) => switch (this) {
    morning => w.pick('Morning', '早上', '早上'),
    afternoon => w.pick('Afternoon', '下午', '下午'),
    evening => w.pick('Evening', '晚上', '晚上'),
    night => w.pick('Late night', '深夜', '深夜'),
    cold => w.pick('Cool weather', '天涼', '天凉'),
    hot => w.pick('Hot weather', '炎熱', '炎热'),
    wet => w.pick('Rain or snow', '雨雪', '雨雪'),
    fog => w.pick('Fog or haze', '霧或煙霞', '雾或霾'),
    sunny => w.pick('Sunny', '晴天', '晴天'),
    cloudy => w.pick('Cloudy or overcast', '多雲或陰天', '多云或阴天'),
    hello => w.pick('Greetings', '打招呼', '打招呼'),
    thanks => w.pick('Thanks', '道謝', '道谢'),
    care => w.pick('How are you?', '關心問候', '关心问候'),
    checkin => w.pick('Check-in', '平安簽到', '平安签到'),
    mild => w.pick('Mild weather', '溫和', '温和'),
  };

  List<String> presets(Words w) {
    final p = w.pick;
    return switch (this) {
      morning => [
        p('Good morning! Enjoy your breakfast.', '早安，慢慢享用早餐吧。', '早安，慢慢享用早餐吧。'),
        p('Good morning! I hope you slept well.', '早安，昨晚睡得好嗎？', '早安，昨晚睡得好吗？'),
        p(
          'A new day is here. Take it at your own pace.',
          '新的一天，按自己的步調慢慢來。',
          '新的一天，按自己的节奏慢慢来。',
        ),
        p("Let in some morning light.", "拉開窗簾，迎接新的一天吧。", "拉开窗帘，迎接新的一天吧。"),
        p("There is no rush this morning.", "早安，今天也可以慢慢來。", "早安，今天也可以慢慢来。"),
        p("What would you like for breakfast?", "今天早上想吃點什麼？", "今天早上想吃点什么？"),
        p(
          "I hope your morning starts with a smile.",
          "願你帶著笑容開始今天。",
          "愿你带着笑容开始今天。",
        ),
        p(
          "A little music might brighten your morning.",
          "放首喜歡的歌，給早晨添點好心情吧。",
          "放首喜欢的歌，给早晨添点好心情吧。",
        ),
      ],
      afternoon => [
        p(
          'Good afternoon! Enjoy a quiet break.',
          '午安，坐下來歇一歇吧。',
          '下午好，坐下来歇一歇吧。',
        ),
        p('Take a moment to relax your shoulders.', '不妨放鬆一下肩膀。', '不妨放松一下肩膀。'),
        p(
          'How about some of your favorite music?',
          '聽首喜歡的歌，輕鬆一下吧。',
          '听首喜欢的歌，轻松一下吧。',
        ),
        p(
          "Have you had a chance to put your feet up?",
          "午後有空坐下來歇一會兒嗎？",
          "午后有空坐下来歇一会儿吗？",
        ),
        p("How about a cup of tea?", "下午了，要不要喝杯茶？", "下午了，要不要喝杯茶？"),
        p("Let your eyes rest for a moment.", "看看遠處，讓眼睛歇一歇吧。", "看看远处，让眼睛歇一歇吧。"),
        p("I hope you have a lovely afternoon.", "祝你下午過得愉快。", "祝你下午过得愉快。"),
        p(
          "Leave a little time for something you enjoy.",
          "下午留點時間做自己喜歡的事吧。",
          "下午留点时间做自己喜欢的事吧。",
        ),
      ],
      evening => [
        p(
          'Good evening! Take some time for yourself.',
          '晚上好，留點時間給自己吧。',
          '晚上好，留点时间给自己吧。',
        ),
        p(
          'It is evening. Remember to turn on the lights.',
          '天色漸暗，記得開燈。',
          '天色渐暗，记得开灯。',
        ),
        p('Enjoy a peaceful evening.', '祝你有個愉快的晚上。', '祝你度过一个愉快的晚上。'),
        p("I hope you enjoy dinner tonight.", "祝你今晚吃得開心。", "祝你今晚吃得开心。"),
        p("How was your day?", "今天過得怎麼樣？", "今天过得怎么样？"),
        p(
          "If you go out tonight, take a well-lit route.",
          "晚上出門，記得走光線充足的路。",
          "晚上出门，记得走光线充足的路。",
        ),
        p(
          "Time to put the day’s tasks aside.",
          "忙了一天，今晚放鬆一下吧。",
          "忙了一天，今晚放松一下吧。",
        ),
        p(
          "An old favorite song might be nice tonight.",
          "今晚聽首熟悉的老歌吧。",
          "今晚听首熟悉的老歌吧。",
        ),
      ],
      night => [
        p('It is late. Rest well tonight.', '夜深了，早點休息吧。', '夜深了，早点休息吧。'),
        p(
          'Keep a light nearby if you get up at night.',
          '夜裏起身，記得先開燈。',
          '夜里起身，记得先开灯。',
        ),
        p('Wishing you a comfortable night.', '祝你今晚睡得安穩。', '祝你今晚睡得安稳。'),
        p("Leave the rest for tomorrow.", "剩下的事，明天再慢慢做吧。", "剩下的事，明天再慢慢做吧。"),
        p("Sweet dreams when you turn in.", "晚安，祝你做個好夢。", "晚安，祝你做个好梦。"),
        p(
          "Keep the path to the door clear tonight.",
          "夜裡走動，留意腳邊的東西。",
          "夜里走动，留意脚边的东西。",
        ),
        p(
          "A quiet moment before bed can feel lovely.",
          "睡前留一點安靜的時間給自己吧。",
          "睡前留一点安静的时间给自己吧。",
        ),
        p("I hope you wake up refreshed.", "願你一覺醒來，精神飽滿。", "愿你一觉醒来，精神饱满。"),
      ],
      cold => [
        p('Take a jacket if you go out.', '外出記得帶件外套。', '出门记得带件外套。'),
        p('A warm layer might feel good today.', '今天可以多穿一件衣服。', '今天可以多穿一件衣服。'),
        p('Keep your hands and feet warm.', '記得讓手腳保持暖和。', '记得让手脚保持暖和。'),
        p("A scarf may feel good outside.", "外面有點涼，可以圍條圍巾。", "外面有点凉，可以围条围巾。"),
        p("A warm drink sounds nice today.", "天涼了，喝點溫熱的飲品吧。", "天凉了，喝点温热的饮品吧。"),
        p(
          "Check the breeze before you head out.",
          "出門前看看風大不大，穿暖一點。",
          "出门前看看风大不大，穿暖一点。",
        ),
        p("Keep a blanket within reach.", "坐著休息時，身邊可以放條薄毯。", "坐着休息时，身边可以放条薄毯。"),
        p(
          "An extra layer is handy if it gets cooler.",
          "怕冷的話，多帶件衣服吧。",
          "怕冷的话，多带件衣服吧。",
        ),
      ],
      hot => [
        p('Keep some water handy.', '記得帶點水。', '记得带点水。'),
        p('Look for shade if you go outside.', '外出時盡量走陰涼的地方。', '出门时尽量走阴凉的地方。'),
        p(
          'Light clothes can help you stay comfortable.',
          '穿輕便透氣的衣服會舒服些。',
          '穿轻便透气的衣服会舒服些。',
        ),
        p("Take a break somewhere cool.", "找個涼快的地方歇一歇吧。", "找个凉快的地方歇一歇吧。"),
        p("Keep out of direct sun when you can.", "外出盡量避開陽光直曬。", "外出尽量避开阳光直晒。"),
        p("A hat may help if you go outside.", "出門可以戴頂帽子遮陽。", "出门可以戴顶帽子遮阳。"),
        p("Take your time on hot days.", "天氣熱，走路不用趕。", "天气热，走路不用赶。"),
        p(
          "Keep the room comfortably cool.",
          "屋裡熱的話，找個通風的地方坐坐。",
          "屋里热的话，找个通风的地方坐坐。",
        ),
      ],
      wet => [
        p('Take an umbrella if you go out.', '出門記得帶傘。', '出门记得带伞。'),
        p('Watch your step on wet paths.', '路面濕滑，慢慢走。', '路面湿滑，慢慢走。'),
        p('Choose shoes with a good grip.', '外出記得穿防滑鞋。', '出门记得穿防滑鞋。'),
        p("Take small steps on wet stairs.", "樓梯濕滑，記得扶穩扶手。", "楼梯湿滑，记得扶稳扶手。"),
        p(
          "Check the rain before you head out.",
          "出門前看看雨勢，別著急。",
          "出门前看看雨势，别着急。",
        ),
        p(
          "Keep your umbrella by the door.",
          "把傘放在門邊，出門就容易記住了。",
          "把伞放在门边，出门就容易记住了。",
        ),
        p(
          "Leave extra time if you are going out.",
          "雨天出門，多留一點時間吧。",
          "雨天出门，多留一点时间吧。",
        ),
        p("Dry your shoes when you come in.", "進門時擦乾鞋底，小心滑倒。", "进门时擦干鞋底，小心滑倒。"),
      ],
      fog => [
        p(
          'Take it slowly if visibility is poor.',
          '看不清路時，記得慢慢走。',
          '看不清路时，记得慢慢走。',
        ),
        p(
          'Look both ways carefully when crossing.',
          '過馬路時留心兩邊的車。',
          '过马路时留心两边的车。',
        ),
        p(
          'Bright clothing can make you easier to see.',
          '穿鮮色衣服，讓人容易看見你。',
          '穿亮色衣服，让人容易看见你。',
        ),
        p(
          "Stay on familiar paths today.",
          "外面看不遠，盡量走熟悉的路吧。",
          "外面看不远，尽量走熟悉的路吧。",
        ),
        p("Keep an eye out for steps.", "視線不好，留意腳下的梯級。", "视线不好，留意脚下的台阶。"),
        p(
          "Give yourself extra time to get around.",
          "出門多留點時間，不用趕路。",
          "出门多留点时间，不用赶路。",
        ),
        p(
          "Wait for a clearer view before crossing.",
          "過馬路時，等看清楚了再走。",
          "过马路时，等看清楚了再走。",
        ),
        p(
          "Stay close to the handrail on stairs.",
          "上下樓梯記得扶好扶手。",
          "上下楼梯记得扶好扶手。",
        ),
      ],
      sunny => [
        p(
          "Enjoy the sunshine from a shady spot.",
          "陽光不錯，坐在樹蔭下也很舒服。",
          "阳光不错，坐在树荫下也很舒服。",
        ),
        p(
          "A hat might come in handy today.",
          "天氣晴朗，出門可以帶頂帽子。",
          "天气晴朗，出门可以带顶帽子。",
        ),
        p(
          "Remember your sunglasses if you need them.",
          "陽光明亮，別忘了太陽眼鏡。",
          "阳光明亮，别忘了太阳眼镜。",
        ),
        p(
          "Take a moment to enjoy the clear sky.",
          "有空抬頭看看晴朗的天空吧。",
          "有空抬头看看晴朗的天空吧。",
        ),
        p(
          "If you go for a walk, look for shade.",
          "散步時可以挑有樹蔭的路。",
          "散步时可以挑有树荫的路。",
        ),
        p("Take some water if you go out.", "晴天出門，記得帶水。", "晴天出门，记得带水。"),
        p("A sunshade might be useful outdoors.", "外出時可以帶把遮陽傘。", "外出时可以带把遮阳伞。"),
        p("Enjoy the light by the window.", "不妨在窗邊坐坐，曬曬太陽。", "不妨在窗边坐坐，晒晒太阳。"),
      ],
      cloudy => [
        p(
          "A cloudy sky can change quickly. Check before you leave.",
          "天上雲多，出門前再看看天氣吧。",
          "天上云多，出门前再看看天气吧。",
        ),
        p("An umbrella might come in handy.", "帶把摺傘，出門更安心。", "带把折叠伞，出门更安心。"),
        p(
          "Take a little time for your favorite music.",
          "天有點陰，聽聽喜歡的音樂吧。",
          "天有点阴，听听喜欢的音乐吧。",
        ),
        p(
          "If the room feels dark, switch on a light.",
          "屋裡光線暗的話，記得開燈。",
          "屋里光线暗的话，记得开灯。",
        ),
        p(
          "Enjoy a quiet moment by the window.",
          "坐在窗邊看看雲，放鬆一下吧。",
          "坐在窗边看看云，放松一下吧。",
        ),
        p(
          "A bright scarf might add a little color today.",
          "穿點喜歡的顏色，給陰天添點亮色。",
          "穿点喜欢的颜色，给阴天添点亮色。",
        ),
        p("Take care on dim stairways.", "樓梯間光線暗，慢慢走。", "楼梯间光线暗，慢慢走。"),
        p(
          "I hope the clouds leave room for a little sunshine.",
          "希望今天雲間也有一點陽光。",
          "希望今天云间也有一点阳光。",
        ),
      ],
      hello => [
        p(
          "Hello! It’s lovely to hear from you.",
          "你好，很高興聽到你的聲音。",
          "你好，很高兴听到你的声音。",
        ),
        p("Hi there. How is your day going?", "你好，今天過得怎麼樣？", "你好，今天过得怎么样？"),
        p(
          "Hello! What would you like to talk about?",
          "你好，想聊點什麼？",
          "你好，想聊点什么？",
        ),
        p("I’m here. Take your time.", "我在，慢慢說吧。", "我在，慢慢说吧。"),
        p(
          "Hello! I hope you’re having a good day.",
          "你好，祝你今天心情愉快。",
          "你好，祝你今天心情愉快。",
        ),
        p("Good to hear your voice again.", "又聽到你的聲音，真好。", "又听到你的声音，真好。"),
        p("Hello! How are you feeling today?", "你好，今天感覺怎麼樣？", "你好，今天感觉怎么样？"),
        p("Here I am. What’s on your mind?", "我在這裡，你想說點什麼？", "我在这里，你想说点什么？"),
      ],
      thanks => [
        p("You’re welcome.", "不客氣。", "不客气。"),
        p("Glad I could help.", "能幫上忙，我很開心。", "能帮上忙，我很开心。"),
        p("Any time. I’m here to help.", "隨時可以找我幫忙。", "随时可以找我帮忙。"),
        p("It’s my pleasure.", "很樂意為你效勞。", "很乐意为你效劳。"),
        p(
          "You’re very welcome. Have a lovely day.",
          "不用客氣，祝你今天過得愉快。",
          "不用客气，祝你今天过得愉快。",
        ),
        p("Of course. Take care.", "別客氣，照顧好自己。", "别客气，照顾好自己。"),
        p("I’m happy that was useful.", "對你有用就好。", "对你有用就好。"),
        p(
          "You’re welcome. Is there anything else?",
          "不客氣，還想問點什麼？",
          "不客气，还想问点什么？",
        ),
      ],
      care => [
        p(
          "Thank you for asking. How are you today?",
          "謝謝你關心我，你今天好嗎？",
          "谢谢你关心我，你今天好吗？",
        ),
        p(
          "I’m here with you. How has your day been?",
          "我在這裡陪你，今天過得怎麼樣？",
          "我在这里陪你，今天过得怎么样？",
        ),
        p(
          "I’m ready for a chat. What’s on your mind?",
          "我願意聽你說，心裡在想什麼？",
          "我愿意听你说，心里在想什么？",
        ),
        p(
          "It’s good to talk with you. How are you feeling?",
          "很高興和你聊天，你感覺怎麼樣？",
          "很高兴和你聊天，你感觉怎么样？",
        ),
        p(
          "Thank you for thinking of me. Have you had a good rest?",
          "謝謝你惦記我，休息得好嗎？",
          "谢谢你惦记我，休息得好吗？",
        ),
        p(
          "I’m here. Did anything make you smile today?",
          "我在，今天有什麼開心的事嗎？",
          "我在，今天有什么开心的事吗？",
        ),
        p(
          "Thanks for checking in. Have you eaten yet?",
          "謝謝你關心，你吃過飯了嗎？",
          "谢谢你关心，你吃过饭了吗？",
        ),
        p(
          "I’m glad you asked. Tell me about your day.",
          "很高興你來問候我，說說你今天的事吧。",
          "很高兴你来问候我，说说你今天的事吧。",
        ),
      ],
      checkin => [
        p("Thank you for checking in.", "謝謝你報平安。", "谢谢你报平安。"),
        p("It’s good to hear from you.", "聽到你的聲音，真開心。", "听到你的声音，真开心。"),
        p("I’m glad to know you’re safe.", "知道你平安，我就放心了。", "知道你平安，我就放心了。"),
        p(
          "All checked in. I hope you feel well today.",
          "已經簽到，願你今天精神好。",
          "已经签到，愿你今天精神好。",
        ),
        p(
          "Your check-in is saved. Take good care of yourself.",
          "已記下這次簽到，照顧好自己。",
          "已记下这次签到，照顾好自己。",
        ),
        p(
          "Thank you for letting me know you’re okay.",
          "謝謝你告訴我一切安好。",
          "谢谢你告诉我一切安好。",
        ),
        p(
          "Checked in. I hope today brings you a smile.",
          "簽到好了，願你今天有件開心事。",
          "签到好了，愿你今天有件开心事。",
        ),
        p(
          "Glad you’re here. I’ve recorded your check-in.",
          "見到你真好，已經幫你記下這次簽到。",
          "见到你真好，已经帮你记下这次签到。",
        ),
      ],
      mild => [
        p(
          'Enjoy a little time by the window.',
          '不妨在窗邊坐坐，看看風景。',
          '不妨在窗边坐坐，看看风景。',
        ),
        p('If you go out, remember your keys.', '出門前記得帶鎖匙。', '出门前记得带钥匙。'),
        p(
          'Take your time with the things you enjoy.',
          '慢慢做點自己喜歡的事吧。',
          '慢慢做点自己喜欢的事吧。',
        ),
        p("Enjoy the gentle weather.", "今天氣溫舒適，好好享受吧。", "今天气温舒适，好好享受吧。"),
        p("A short stroll might be nice.", "有空的話，可以出去散散步。", "有空的话，可以出去散散步。"),
        p("How about sitting by an open window?", "坐在窗邊透透氣，好嗎？", "坐在窗边透透气，好吗？"),
        p(
          "A light layer should be comfortable.",
          "今天穿件薄外衣就挺舒服。",
          "今天穿件薄外衣就挺舒服。",
        ),
        p(
          "It might be a nice day to tend your plants.",
          "今天不冷不熱，有空看看花草吧。",
          "今天不冷不热，有空看看花草吧。",
        ),
      ],
    };
  }

  String get key => 'warmReminder.$name';
  List<String> get custom => preferences.value?.getStringList(key) ?? const [];
  String storage(Words w) => '$key.${w.pick("en", "hk", "cn")}';
  List<String> choices(Words w) {
    final saved = preferences.value?.getStringList(storage(w));
    if (saved != null && saved.isNotEmpty) return saved;
    return {...custom, ...presets(w)}.toList();
  }
}

final localReplies = ReminderRotation();

class ReminderRotation {
  final _random = Random();
  final _bags = <String, ({List<String> remaining, String signature})>{};
  final _last = <String, String>{};
  String next(ReminderGroup group, Words words) {
    final key = group.storage(words);
    final choices = group.choices(words);
    final signature = choices.join('\n');
    var bag = _bags[key];
    if (bag == null || bag.remaining.isEmpty || bag.signature != signature) {
      final items = [...choices]..shuffle(_random);
      if (items.length > 1 && items.last == _last[key]) {
        items.insert(0, items.removeLast());
      }
      bag = (remaining: items, signature: signature);
      _bags[key] = bag;
    }
    return _last[key] = bag.remaining.removeLast();
  }
}

class ReminderSettings extends StatelessWidget {
  const ReminderSettings({
    super.key,
    this.dialogue = false,
    this.checkIn = false,
  });
  final bool dialogue, checkIn;

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = w.pick;
    final categories = dialogue
        ? {
            p('Daily conversation', '日常對話', '日常对话'): [
              ReminderGroup.hello,
              ReminderGroup.thanks,
              ReminderGroup.care,
            ],
          }
        : checkIn
        ? {
            p('Check-in greeting', '簽到問候', '签到问候'): [ReminderGroup.checkin],
          }
        : {
            p('Time of day', '時段', '时段'): [
              ReminderGroup.morning,
              ReminderGroup.afternoon,
              ReminderGroup.evening,
              ReminderGroup.night,
            ],
            p('Weather', '天氣', '天气'): [
              ReminderGroup.sunny,
              ReminderGroup.cloudy,
              ReminderGroup.wet,
              ReminderGroup.fog,
            ],
            p('Temperature', '溫度與體感', '温度与体感'): [
              ReminderGroup.hot,
              ReminderGroup.cold,
              ReminderGroup.mild,
            ],
          };
    return ExpansionTile(
      leading: const Icon(Icons.library_books_outlined),
      title: Text(p('Local presets', '本機預設話術', '本地预设话术')),
      subtitle: Text(categories.keys.join(' · ')),
      children: [
        for (final entry in categories.entries)
          ExpansionTile(
            title: Text(entry.key),
            tilePadding: const EdgeInsets.only(left: 28, right: 16),
            children: [
              for (final group in entry.value)
                ListTile(
                  minTileHeight: 60,
                  contentPadding: const EdgeInsets.only(left: 40, right: 16),
                  title: Text(group.label(w)),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _PhraseEditor(group),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _PhraseEditor extends StatefulWidget {
  const _PhraseEditor(this.group);
  final ReminderGroup group;
  @override
  State<_PhraseEditor> createState() => _PhraseEditorState();
}

class _PhraseEditorState extends State<_PhraseEditor> {
  final drafts = <TextEditingController>[];
  int index = 0;
  bool busy = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (drafts.isNotEmpty) return;
    index = int.parse(Words(context).pick('0', '1', '2'));
    for (final locale in locales) {
      drafts.add(
        TextEditingController(
          text: widget.group.choices(Words.forLocale(locale)).join('\n'),
        ),
      );
    }
  }

  @override
  void dispose() {
    for (final draft in drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    final w = Words(context);
    final lists = [
      for (final draft in drafts)
        draft.text
            .split('\n')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList(),
    ];
    final empty = lists.indexWhere((lines) => lines.isEmpty);
    if (empty >= 0) {
      setState(() => index = empty);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            w.pick('Keep at least one line.', '請保留至少一句。', '请保留至少一句。'),
          ),
        ),
      );
      return;
    }
    setState(() => busy = true);
    try {
      final prefs = preferences.value!;
      for (var i = 0; i < locales.length; i++) {
        final words = Words.forLocale(locales[i]);
        if (lists[i].join('\n') == widget.group.choices(words).join('\n')) {
          continue;
        }
        if (!await prefs.setStringList(widget.group.storage(words), lists[i])) {
          throw StateError('Save failed');
        }
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(w.error)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = Words(context), p = w.pick;
    return Scaffold(
      appBar: AppBar(title: Text(widget.group.label(w))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('English')),
                ButtonSegment(value: 1, label: Text('繁體')),
                ButtonSegment(value: 2, label: Text('简体')),
              ],
              selected: {index},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => index = v.single),
            ),
            const SizedBox(height: 16),
            Text(
              p(
                'One reply per line. Add, edit or remove lines. Replies play in random order.',
                '每行一句，可新增、修改或刪除。播報時會隨機選用。',
                '每行一句，可添加、修改或删除。播报时会随机选用。',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: ValueKey(index),
              controller: drafts[index],
              maxLines: null,
              minLines: 5,
              enabled: !busy,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
            TextButton(
              onPressed: busy
                  ? null
                  : () => drafts[index].text = widget.group
                        .presets(Words.forLocale(locales[index]))
                        .join('\n'),
              child: Text(
                p(
                  'Restore defaults for this language',
                  '還原此語言的預設內容',
                  '恢复此语言的默认内容',
                ),
              ),
            ),
            FilledButton(
              onPressed: busy ? null : save,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
              child: Text(w.save),
            ),
          ],
        ),
      ),
    );
  }
}
