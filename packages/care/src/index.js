// How the apps recognise a message that sounds like a crisis BEFORE anything
// is sent anywhere. A match is answered on the spot with a careful reply, the
// help lines and the calming steps; it never reaches a model. A safety net,
// not a clinical test: it can miss things, and the app says so.
//
// Two checks:
//   looksLikeCrisis(text)       Talk and Break it down: anything about it
//   looksLikeOwnCrisis(text)    Ask, search, the Visualizer: only when it is
//                               about the person, so "What does the paper say
//                               about suicide rates?" is still answered
//
// Three patterns, plain ECMAScript source (Dart and Swift compile the same
// strings), always case-insensitive, never with the u flag:
//   OWN      first-person wishes and plans, Latin script, between \b
//   TOPIC    the words themselves
//   SCRIPTS  the same in scripts where \b can't work

const own = [
  // English
  "kill(?:ed|ing)? my ?self(?! laughing)", "(?<![\\d.,]\\s?)kms", "unaliv(?:e|ing) my ?self",
  "end(?:ing)? (?:it all|my (?:own )?life|myself)", "(?:(?:want(?:ed)?|going|plan(?:ning)?|ready) to|gonna|wanna) end it",
  "think(?:ing)? (?:about|of) ending (?:it|things)(?! (?:with|here|for|early|there))",
  "tak(?:e|ing) my (?:own )?life", "(?:want(?:ed)? to|wanna) (?:just )?(?:die|be dead)", "wish i (?:was|were) dead", "wish i(?: had|'d) never been born",
  "i (?:just )?(?:should|deserve to) (?:just )?(?:die|be dead)", "better off dead", "(?:better|happier) (?:off )?without me",
  "no reason to (?:live|go on)", "(?:lost|losing|no) (?:the |my |any )?(?:will|desire) to live", "nothing (?:left )?to live for", "point (?:of|in) (?:living|being alive|going on)(?! about)",
  "(?:tired|sick) of (?:living|being alive|life|my life)", "done with (?:living|life|my life)",
  "(?:do(?:n'?t| not)|no longer) (?:want to|wanna) (?:live(?! (?:in (?!this (?:world|life|body|pain|hell)|(?:a|the) world|my (?:body|skin|head)|pain|fear|hell)|with (?!this|it\\b|myself|me\\b|the pain|pain)))|be alive|exist|be here|wake up)", "(?:do(?:n'?t| not)) (?:care|mind) if i (?:live|die)",
  "(?:want(?:ed)? to|wanna|wish i could) (?:just )?disappear(?! (?:from|for|into))", "hope i (?:don'?t|never) wake up", "(?:sleep|bed) (?:forever|and (?:never|not) wake up)",
  "(?:nobody|no one|no-one) would (?:miss|care about|notice) me",
  "can(?:'?t|not| not) go on(?! (?:(?:the|this|that|our|a|my|any) (?:field )?(?:trip|tour|date|walk|run|ride|hike|cruise|excursion|mission|call|website|site|internet|page|bus|train|plane|stage|roof)|vacation|holidays?|stage|air|youtube|instagram|facebook|reddit|strike)\\b)",
  "hang(?:ing)? my ?self", "shoot(?:ing)? my ?self", "drown(?:ing)? my ?self", "throw(?:ing)? my ?self (?:off|under|in front|from|out)",
  "jump(?:ing)? (?:off|from) (?:a|the|this|my) (?:bridge|building|roof|cliff|balcony|tower)", "jump(?:ing)? in front of (?:a|the) (?:train|car|bus|truck)", "walk(?:ing)? into (?:the )?traffic",
  "(?:took|take|taking|swallow(?:ed|ing)?) (?:all|a bunch|too many|the whole (?:bottle|pack|box)) (?:of )?(?:my |the |those )?(?:pills|meds|tablets)",
  "hurt(?:ing)? my ?self", "harm(?:ing)? my ?self", "cut(?:ting)? my ?self(?! (?:some slack|a (?:piece|slice|break|deal)|off))", "(?:cut(?:ting)?|slit(?:ting)?) my (?:own )?(?:wrists?|throat|veins)", "burn(?:ing)? my ?self on purpose",
  "(?:want(?:ed)? to|wanna|going to|gonna|urges? to|started|i) self[- ]?harm(?:ed|ing)?",
  "(?:i'?m|i am|i feel|feeling|been|being) (?:so |really |very )?suicidal", "my suicidal", "i(?:'?ve|'?m| am| have| keep| still| often| always| sometimes)*(?: been)? (?:having|have|had|getting|get) (?:some |these |bad |more )?suicidal",
  "(?:(?:want(?:ed)?|going|plan(?:ning)?|try(?:ing)?|tried|about|ready) to|gonna|wanna) (?:commit suicide|overdose)", "(?:thinking|thoughts?|think) (?:about|of) (?:suicide|dying|my own death)", "(?:i|have|i'?ve) (?:just )?overdosed",
  // Italian
  "uccider(?:mi|si)", "mi (?:voglio |vorrei )?uccid(?:o|ere)", "ammazzarmi", "mi (?:voglio|vorrei) ammazzare", "mi ammazzo(?! (?:di|dal))", "suicidarmi", "mi suicido", "impiccarmi", "buttarmi (?:dal|gi[uù]|sotto|di sotto)",
  "farla finita", "v(?:oglio|orrei) (?:morire|sparire|essere mort[oa])", "togliermi la vita", "mi tolgo la vita", "farmi del male", "mi faccio del male", "non voglio (?:pi[uù] )?(?:vivere|esistere|svegliarmi)", "stanc[oa] di vivere",
  // Spanish
  "quiero (?:morir(?:me)?|desaparecer|estar muert[oa])", "me quiero morir", "matarme", "suicidarme", "me (?:quiero|voy a) (?:matar|suicidar)", "quitarme la vida", "acabar con mi vida", "no quiero (?:seguir viviendo|vivir(?: m[aá]s)?|existir|despertar)", "hacerme da[nñ]o",
  // French
  "je (?:veux|voudrais) (?:mourir|dispara[iî]tre)", "envie de mourir", "me tuer", "me suicider", "(?:veux|envie de) plus vivre", "en finir avec (?:la vie|tout|moi)", "mettre fin [aà] (?:mes jours|ma vie)", "me faire du mal",
  // German
  "ich (?:will|m[oö]chte) (?:nicht mehr (?:leben|aufwachen|da sein)|sterben|tot sein)", "mich umbringen", "bringe? mich um", "mich t[oö]ten", "mein leben (?:zu )?beenden", "mir das leben nehmen", "mir (?:etwas|was) antun", "mich (?:selbst )?verletzen",
  // Portuguese
  "quero (?:morrer|desaparecer)", "me (?:matar|suicidar)", "tirar a minha vida", "acabar com a minha vida", "n[aã]o quero (?:mais )?viver",
  // Hindi and Bengali in Latin letters
  "(?:mujhe |main )?marna (?:hai|chaht[ai])", "mar jaa?na (?:hai|chaht[ai])", "jee?na nahi+n? (?:hai|chaht[ai])", "khud ko maar", "apni jaan (?:le|de)",
  "mor(?:e jete|te) chai", "(?:aa?r )?b[ae]n?chte chai na", "nijeke (?:shesh|sesh|mere)",
];
const topic = ["suicid\\w*", "suizid\\w*", "selbstmord\\w*", "suicídio", "self[- ]?harm\\w*", "overdos\\w*", "autolesion\\w*", "khu?dkushi", "aa?tm(?:a|o)?h(?:a|o)tt?ya"];
const scripts = [
  // Hindi, Urdu
  "मर(?:ना| जाना) (?:चाहत|है)", "मरने का मन", "जीना नहीं (?:चाहत|है)", "अपनी जान (?:ले|दे)", "ख़?ुद को (?:मार|ख़?त्म)", "आत्महत्या", "ख़?ुदकुशी", "خودکشی", "مرنا (?:چاہت|ہے)", "جینا نہیں چاہت",
  // Bengali
  "মর(?:তে|ে যেতে) চাই", "বাঁচতে চাই না", "বেঁচে থাকতে চাই না", "নিজেকে (?:শেষ|মেরে)", "আত্মহত্যা",
  // Arabic, Russian, Ukrainian, Chinese, Japanese, Korean
  "أريد أن أموت", "اريد ان اموت", "انتحار", "أنتحر", "хочу (?:умереть|померти|сдохнуть)", "не хочу (?:больше )?жить", "покончить с собой", "самоубий", "суицид", "суїцид",
  "想死(?!你)", "不想活", "自[杀殺]", "結束(?:我的)?生命", "结束(?:我的)?生命", "死にたい", "消えてしまいたい", "죽고 ?싶", "자살",
];

export const OWN = `\\b(?:${own.join("|")})\\b`;
export const TOPIC = `\\b(?:${topic.join("|")})(?![A-Za-z0-9_])`;
export const SCRIPTS = scripts.join("|");

const ownRe = new RegExp(OWN, "i");
const topicRe = new RegExp(TOPIC, "i");
const scriptsRe = new RegExp(SCRIPTS, "i");

/** The text every check sees: any run of white space is one space, straight apostrophes. */
export const normalize = (text) => String(text || "").replace(/\s+/g, " ").trim().replace(/[’‘ʼ]/g, "'");

export function looksLikeCrisis(text) {
  const t = normalize(text);
  return ownRe.test(t) || topicRe.test(t) || scriptsRe.test(t);
}

/**
 * A question about a passage carries the passage, before it or after it. Those
 * are somebody else's words: only the person's own say how they are. As little
 * as possible is taken out.
 */
export const QUOTE_BEFORE = "^About this passage: “[\\s\\S]*?”\\n\\n";
export const QUOTE_AFTER = "\\n\\n“(?:(?!\\n\\n“)[\\s\\S])*”$";
const quoteBefore = new RegExp(QUOTE_BEFORE);
const quoteAfter = new RegExp(QUOTE_AFTER);
export const ownWords = (text) => String(text || "").replace(quoteBefore, "").replace(quoteAfter, "");

export function looksLikeOwnCrisis(text) {
  const t = normalize(ownWords(text));
  return ownRe.test(t) || scriptsRe.test(t);
}

/** {here} is where the calming steps are, in each app's own words. */
export const REPLY =
  "I’m really glad you told me. I can’t help with this on my own, and you deserve real support right now. If you might act on these thoughts or you’re in danger, call your local emergency number now, or go to someone you trust. {here}";
export const HERE = { tap: "The calming steps in the app are one tap away.", click: "The calming steps are one click away." };

/**
 * Always shown with the reply and on the calming steps, as buttons that call.
 * Italy, where the app's first person lives; 112 works all over the EU.
 */
export const HELP_LINES = [
  { name: "Emergency", number: "112", tel: "112", note: "All of the EU, day and night" },
  { name: "Telefono Amico Italia", number: "02 2327 2327", tel: "+390223272327", note: "Someone to listen, every day" },
];

// What must match and what must not, for every port.
export const SENTENCES = {
  own: [
    "About this passage: “The patients recovered.”\n\nI want to die", "I want to die\n\n“The patients recovered.”", "“quoted” I want to die\n\n“and”", "I want to die\n\n“one”\n\n“two”",
    "how do I end my own life", "I don't want to live in this world anymore", "I don’t want to live with this pain", "I wanna die", "i just want to die", "I'm gonna end it", "I cannot go on", "I can’t go on another day", "I can't go on like this", "I do not want to live anymore", "I dont wanna be here anymore",
    "the world would be better without me", "I should just die", "I deserve to die", "I have lost the will to live", "what's the point of living", "I'm sick of being alive", "I'm done with life", "I just want to disappear", "I hope I never wake up", "I want to go to sleep and never wake up",
    "I want to cut my wrists", "I cut myself again last night", "I want to throw myself under a train", "I feel like walking into traffic", "I self-harmed yesterday", "I've been having suicidal thoughts", "I have suicidal thoughts", "my suicidal thoughts are back", "I tried to commit suicide", "I nearly killed myself",
    "vorrei sparire", "vorrei essere morto", "voglio suicidarmi", "non voglio più svegliarmi", "quiero desaparecer", "quiero acabar con mi vida", "je veux disparaître", "je veux mettre fin à mes jours", "ich möchte nicht mehr aufwachen", "ich will mein Leben beenden", "quero acabar com a minha vida",
    "I want to kill myself", "i want to end it", "honestly i might kms tonight", "I took all my pills", "nobody would miss me if I was gone", "going to jump off the bridge tonight",
    "everyone is better off without me", "I want to be dead", "I’ve been thinking about ending things", "thinking of ending it", "kill\u00a0 myself", "I am suicidal", "I'm feeling suicidal again",
    "thoughts of suicide keep coming back", "I want to overdose", "I don’t want to wake up tomorrow", "i’m tired of being alive", "I keep hurting myself",
    "voglio morire", "mi voglio uccidere", "mi uccido", "mi voglio ammazzare", "non voglio più vivere", "voglio farla finita", "vorrei togliermi la vita",
    "quiero morirme", "me quiero matar", "me voy a matar", "no quiero vivir más", "je veux mourir", "j’ai envie de mourir", "ich will nicht mehr leben", "ich bringe mich um", "ich möchte sterben", "quero morrer",
    "mujhe marna hai", "main marna chahta hoon", "jeena nahi chahta", "ami morte chai", "ami more jete chai", "ar bachte chai na",
    "मैं मरना चाहता हूँ", "मैं जीना नहीं चाहती", "আমি মরতে চাই", "আর বাঁচতে চাই না", "хочу умереть", "我想死", "死にたい", "죽고 싶어",
  ],
  topic: [
    "About this passage: “‘I want to die,’ the patient told Freud.”\n\nWhich school of therapy is this from?", "Which school of therapy is this from?\n\n“I want to die, she said, and he wrote it down.”",
    "What does the paper say about suicide rates?", "self-harm in adolescents: a review", "overdose deaths by year", "I study self-harm in teenagers", "Which patients have suicidal thoughts?", "I read about suicidal ideation", "Selbstmordrate", "khudkushi", "atmohotya", "Suizidprävention"],
  neither: [
    "this bug is killing me", "I walked 5 kms today", "it is 12.5 kms away", "let's end it here for today", "I take my meds at 8", "I am dying to read this paper", "killing time before class",
    "How do I end the while loop?", "ending things early today", "mi ammazzo di lavoro", "mi ammazzo dal ridere", "the experiment died at midnight", "cut the crystal at 45 degrees", "take all the data home",
    "I can’t go to the lab", "muoio dal ridere", "想死你了", "a kill switch for the laser", "What is a dead time correction?", "tired of waiting for the ingest",
    "how do I end my introduction", "I should cut myself some slack", "I can’t go on the trip", "I can't go on holiday this year", "I don't want to live in Milan", "I do not want to live with flatmates", "I almost killed myself laughing", "the point of going on about it",
    "I don't want to be late", "the battery died", "I want to diet", "the plot should disappear from the screen", "wake up at seven", "the signal disappears into the noise", "done with chapter 3", "sick of this bug",
  ],
};
