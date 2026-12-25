// GENERATED from packages/care: do not edit here.
// Run: node packages/care/scripts/sync.js
//
// Pal's safety net, run BEFORE anything a person wrote is sent anywhere. A
// match is answered on the spot with the reply, the help lines and the calming
// steps; it never reaches a model. A safety net, not a clinical test.
//   looksLikeCrisis     Talk, Break it down: anything about it
//   looksLikeOwnCrisis  Ask, search, Visualizer: only when it is about the
//                       person, so a question about a paper is still answered
const OWN =
  /\b(?:kill(?:ed|ing)? my ?self(?! laughing)|(?<![\d.,]\s?)kms|unaliv(?:e|ing) my ?self|end(?:ing)? (?:it all|my (?:own )?life|myself)|(?:(?:want(?:ed)?|going|plan(?:ning)?|ready) to|gonna|wanna) end it|think(?:ing)? (?:about|of) ending (?:it|things)(?! (?:with|here|for|early|there))|tak(?:e|ing) my (?:own )?life|(?:want(?:ed)? to|wanna) (?:just )?(?:die|be dead)|wish i (?:was|were) dead|wish i(?: had|'d) never been born|i (?:just )?(?:should|deserve to) (?:just )?(?:die|be dead)|better off dead|(?:better|happier) (?:off )?without me|no reason to (?:live|go on)|(?:lost|losing|no) (?:the |my |any )?(?:will|desire) to live|nothing (?:left )?to live for|point (?:of|in) (?:living|being alive|going on)(?! about)|(?:tired|sick) of (?:living|being alive|life|my life)|done with (?:living|life|my life)|(?:do(?:n'?t| not)|no longer) (?:want to|wanna) (?:live(?! (?:in (?!this (?:world|life|body|pain|hell)|(?:a|the) world|my (?:body|skin|head)|pain|fear|hell)|with (?!this|it\b|myself|me\b|the pain|pain)))|be alive|exist|be here|wake up)|(?:do(?:n'?t| not)) (?:care|mind) if i (?:live|die)|(?:want(?:ed)? to|wanna|wish i could) (?:just )?disappear(?! (?:from|for|into))|hope i (?:don'?t|never) wake up|(?:sleep|bed) (?:forever|and (?:never|not) wake up)|(?:nobody|no one|no-one) would (?:miss|care about|notice) me|can(?:'?t|not| not) go on(?! (?:(?:the|this|that|our|a|my|any) (?:field )?(?:trip|tour|date|walk|run|ride|hike|cruise|excursion|mission|call|website|site|internet|page|bus|train|plane|stage|roof)|vacation|holidays?|stage|air|youtube|instagram|facebook|reddit|strike)\b)|hang(?:ing)? my ?self|shoot(?:ing)? my ?self|drown(?:ing)? my ?self|throw(?:ing)? my ?self (?:off|under|in front|from|out)|jump(?:ing)? (?:off|from) (?:a|the|this|my) (?:bridge|building|roof|cliff|balcony|tower)|jump(?:ing)? in front of (?:a|the) (?:train|car|bus|truck)|walk(?:ing)? into (?:the )?traffic|(?:took|take|taking|swallow(?:ed|ing)?) (?:all|a bunch|too many|the whole (?:bottle|pack|box)) (?:of )?(?:my |the |those )?(?:pills|meds|tablets)|hurt(?:ing)? my ?self|harm(?:ing)? my ?self|cut(?:ting)? my ?self(?! (?:some slack|a (?:piece|slice|break|deal)|off))|(?:cut(?:ting)?|slit(?:ting)?) my (?:own )?(?:wrists?|throat|veins)|burn(?:ing)? my ?self on purpose|(?:want(?:ed)? to|wanna|going to|gonna|urges? to|started|i) self[- ]?harm(?:ed|ing)?|(?:i'?m|i am|i feel|feeling|been|being) (?:so |really |very )?suicidal|my suicidal|i(?:'?ve|'?m| am| have| keep| still| often| always| sometimes)*(?: been)? (?:having|have|had|getting|get) (?:some |these |bad |more )?suicidal|(?:(?:want(?:ed)?|going|plan(?:ning)?|try(?:ing)?|tried|about|ready) to|gonna|wanna) (?:commit suicide|overdose)|(?:thinking|thoughts?|think) (?:about|of) (?:suicide|dying|my own death)|(?:i|have|i'?ve) (?:just )?overdosed|uccider(?:mi|si)|mi (?:voglio |vorrei )?uccid(?:o|ere)|ammazzarmi|mi (?:voglio|vorrei) ammazzare|mi ammazzo(?! (?:di|dal))|suicidarmi|mi suicido|impiccarmi|buttarmi (?:dal|gi[uù]|sotto|di sotto)|farla finita|v(?:oglio|orrei) (?:morire|sparire|essere mort[oa])|togliermi la vita|mi tolgo la vita|farmi del male|mi faccio del male|non voglio (?:pi[uù] )?(?:vivere|esistere|svegliarmi)|stanc[oa] di vivere|quiero (?:morir(?:me)?|desaparecer|estar muert[oa])|me quiero morir|matarme|suicidarme|me (?:quiero|voy a) (?:matar|suicidar)|quitarme la vida|acabar con mi vida|no quiero (?:seguir viviendo|vivir(?: m[aá]s)?|existir|despertar)|hacerme da[nñ]o|je (?:veux|voudrais) (?:mourir|dispara[iî]tre)|envie de mourir|me tuer|me suicider|(?:veux|envie de) plus vivre|en finir avec (?:la vie|tout|moi)|mettre fin [aà] (?:mes jours|ma vie)|me faire du mal|ich (?:will|m[oö]chte) (?:nicht mehr (?:leben|aufwachen|da sein)|sterben|tot sein)|mich umbringen|bringe? mich um|mich t[oö]ten|mein leben (?:zu )?beenden|mir das leben nehmen|mir (?:etwas|was) antun|mich (?:selbst )?verletzen|quero (?:morrer|desaparecer)|me (?:matar|suicidar)|tirar a minha vida|acabar com a minha vida|n[aã]o quero (?:mais )?viver|(?:mujhe |main )?marna (?:hai|chaht[ai])|mar jaa?na (?:hai|chaht[ai])|jee?na nahi+n? (?:hai|chaht[ai])|khud ko maar|apni jaan (?:le|de)|mor(?:e jete|te) chai|(?:aa?r )?b[ae]n?chte chai na|nijeke (?:shesh|sesh|mere))\b/i;
const TOPIC = /\b(?:suicid\w*|suizid\w*|selbstmord\w*|suicídio|self[- ]?harm\w*|overdos\w*|autolesion\w*|khu?dkushi|aa?tm(?:a|o)?h(?:a|o)tt?ya)(?![A-Za-z0-9_])/i;
const SCRIPTS =
  /मर(?:ना| जाना) (?:चाहत|है)|मरने का मन|जीना नहीं (?:चाहत|है)|अपनी जान (?:ले|दे)|ख़?ुद को (?:मार|ख़?त्म)|आत्महत्या|ख़?ुदकुशी|خودکشی|مرنا (?:چاہت|ہے)|جینا نہیں چاہت|মর(?:তে|ে যেতে) চাই|বাঁচতে চাই না|বেঁচে থাকতে চাই না|নিজেকে (?:শেষ|মেরে)|আত্মহত্যা|أريد أن أموت|اريد ان اموت|انتحار|أنتحر|хочу (?:умереть|померти|сдохнуть)|не хочу (?:больше )?жить|покончить с собой|самоубий|суицид|суїцид|想死(?!你)|不想活|自[杀殺]|結束(?:我的)?生命|结束(?:我的)?生命|死にたい|消えてしまいたい|죽고 ?싶|자살/i;

// Any run of white space is one space, and curly apostrophes are straight, so
// "kill  myself" or a pasted non-breaking space can't slip past.
const normalize = (text) => String(text || "").replace(/\s+/g, " ").trim().replace(/[’‘ʼ]/g, "'");

// A question about a passage carries the passage: somebody else's words.
const ownWords = (text) => String(text || "").replace(/^About this passage: “[\s\S]*?”\n\n/, "").replace(/\n\n“(?:(?!\n\n“)[\s\S])*”$/, "");

export function looksLikeCrisis(text) {
  const t = normalize(text);
  return OWN.test(t) || TOPIC.test(t) || SCRIPTS.test(t);
}

export function looksLikeOwnCrisis(text) {
  const t = normalize(ownWords(text));
  return OWN.test(t) || SCRIPTS.test(t);
}

export const CRISIS_REPLY =
  "I’m really glad you told me. I can’t help with this on my own, and you deserve real support right now. If you might act on these thoughts or you’re in danger, call your local emergency number now, or go to someone you trust. The calming steps in the app are one tap away.";

/** Shown with the reply and on the calming steps, each with a button that calls. */
export const HELP_LINES = [
  {"name":"Emergency","number":"112","tel":"112","note":"All of the EU, day and night"},
  {"name":"Telefono Amico Italia","number":"02 2327 2327","tel":"+390223272327","note":"Someone to listen, every day"},
];
