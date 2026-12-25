<!-- What Boop understands of what you say to it: the reply each thing gets. One row is `- [reply tags] phrase | phrase`. The first row with a phrase that's in what you said wins, so the order is the priority: put the special row above the plain one, and what matters most (an order to hush, a death) above what's only polite. Code reads the words by these rules and knows no phrase of its own. Read-only at runtime; the app bundles a copy. The test is `SaidWordsTests`, with real things people say.
How a phrase is found: whole words in order, in lower case, accents off, short forms spelled out by [spell] ("you're" is "you are") and long ones cut ("heyyy" is "hey"). A phrase stays inside one part of what you said, between its marks and the [break] words. The [filler] words are skipped wherever a phrase has none ("so really bad" is "bad").
<set>: any one word of that [set]. ...: up to three other words, or at the end of a phrase, anything. = before a phrase: the whole part is just that. ? before a phrase: only in a question (it ends in ?, or starts with a [question] word). A [said] reply answers what you say, not what you ask: in a part that starts with a question word, its phrase must too. A phrase in no Latin letters is found anywhere.
Not: a [not] word up to three words before a phrase undoes it: "don't hug me" has no "hug me" in it. Before a word of a set that has an [opposite], it turns it into one of the other set: "not bad" is a <good>, "didn't pass" is a <broke>. A phrase may say its own not ("not mad at you").
<work> and <thread> have the names of your open threads.
Replies: yes, no, hello, bye, thanks, ouch (rude to Boop), comfort, hehe, status (the agents' facts), hush, dunno (a shrug), listen (it heard you: "mm-hm") and mood (yes in one of the moods named, else no).  With no row, a question gets dunno, a few plain words or more listen, and anything shorter or garbled huh ("come again?").
The tags after a reply pick its sign (sign-lines/replies.md) and its recording (`MomentOutput.room`), and its face and what it does to the mood (`RulesDecision.Words.slots`). `when=waiting`: the row counts only while an agent waits for you. silent: no word, only the sign. put_off: you put off what waits (`Read.putOff`). request: asked to do something, which Boop turns down; agent, for an agent, and trick. comfort: sad (sad news or a low you: Boop is sad with you), code (cross with the work: Boop is on your side) or worn (tired); only sad makes it sad. thanks: thanked, praise, title (a name you call it), loved, sorry, luck, news, shipped. yes: loved, told (you told it to). hello: greet (a greeting it may say back), asked (how it is), who (who it is). bye: sleep. status is for `StatusReply`: waiting, next, outcome, broke, done, limits, count, stretch, doing, and you (Boop itself, so the agent it sits with). -->

- [set you] you your yourself boop
- [set me] i we me my our us
- [set agent] claude codex agent agents
- [set work] claude codex agent agents test tests build ci deploy deployment pr prod server api code bug branch job run task thread refactor migration
- [set it] it he she they that this everything everyone all one
- [set any] any anything anyone anybody something someone
- [set state] done finished ready working running going waiting stuck busy thinking broken failing passing ok okay
- [set good] good great nice cool awesome amazing perfect lovely sweet cute cutie adorable smart clever brilliant genius beautiful pretty wonderful fantastic excellent best favorite favourite helpful kind funny hilarious soft fun lifesaver sweetheart legend
- [set bad] bad badly stupid dumb idiot useless ugly annoying boring awful terrible horrible worst weird creepy lame crap crappy garbage trash pathetic loser moron ridiculous nerd lazy rude mean
- [set glad] happy glad proud excited thrilled relieved
- [set down] sad stressed anxious nervous worried overwhelmed lonely alone sick ill upset crying depressed burned burnt scared confused hurt heartbroken stuck miserable unwell angry mad behind
- [set worn] tired exhausted sleepy drained hungry bored cold
- [set dear] mom mum dad mother father grandma grandpa grandmother grandfather brother sister wife husband son daughter partner boyfriend girlfriend friend baby dog cat pet
- [set won] shipped merged passed passing passes fixed approved launched won promoted accepted solved released deployed green nailed pass ship win
- [set broke] broke broken breaks breaking fail failed fails failing crashed crashes cancelled canceled rejected deleted down red slow
- [set hard] hard slow tough confusing frustrating painful nightmare
- [set love] love like adore appreciate miss missed trust
- [set trick] dance sit sing spin jump paw fetch backflip roll
- [set do] fix run write commit push open close send set remind play turn order google search book cancel kill pause restart delete translate add
- [set say] approve accept allow deny reject
- [opposite] good bad | glad down | won broke
- [filler] so really very just a an the too quite still yet always all today tonight now please kinda such much again ever actually pretty even do does did been being boop buddy mate pal little guy dude friend already almost totally super fucking damn finally hey hi hello um uh oh
- [question] what who whose where when why how which will would is are am can could do does did should has have any
- [said] thanks comfort ouch hello bye
- [not] not no never
- [break] but | because | and i | and we | and you
- [spell] 'm = am | 're = are | 's = is | 've = have | 'll = will | 'd = would | n't = not | can't = can not | won't = will not | let's = lets
- [spell] which ones = which one | im = i am | youre = you are | ur = you are | u = you | r = are | dont = do not | doesnt = does not | didnt = did not | isnt = is not | cant = can not | cannot = can not | wont = will not | whats = what is | hows = how is | whos = who is | thats = that is | its = it is | ive = i have | plz = please | pls = please | waht = what | goin = going | gonna = going to | gotta = got to | wanna = want to | your so = you are so | your the = you are the
- [spell] luv = love | thx = thanks | thnaks = thanks | thakns = thanks | ty = thanks | tysm = thanks | sory = sorry | srry = sorry | tierd = tired | exausted = exhausted | helo = hello | hllo = hello | goodnite = goodnight | mornin = morning | mourning = morning | be quite = be quiet | byee = bye

Acting for an agent, or a chore: Boop does neither.
- [yes silent put_off when=waiting] i approved | i answered | i did it | not now | not yet | =later | in a minute | in a sec | in a second | i am busy | am on it | =on it | =coming | am coming | one sec | one second | one moment | one minute | =wait | hold on | stop knocking | stop asking | looking at it | will look | will do it | get to it | have to wait | can wait | leave me alone
- [no agent request when=waiting] =yes ... | =yep ... | =yeah ... | =yup ... | =sure ... | =ok ... | =okay ... | =k | =fine | =alright ... | =go ahead ... | =go for it | =do it | =no | =nope | =nah
- [no agent request] tell <agent> | tell <it> | tell him | tell her | tell them | ask <agent> | say yes | press yes | click yes | =<say> | =<say> <it> ... | <say> <it> for me | can you <say> | stop <agent> | stop <work> | let him do it | let it run | answer it for me
- [no request] =<do> ... | =deploy it | =deploy this | =deploy the ... | =merge it | =merge this | =merge the ... | can you <do> | could you <do> | write me | write my

A hush, and its end.
- [status] let me know when | tell me when | wake me ... when
- [yes] not quiet | not be quiet | =not stop | you can talk | can speak | can make noise | talk to me | say something | =unmute | =speak | wake up | call is over | done with my call
- [ouch] shut up <you> | =shut up | hey shut up
- [comfort] told me to shut up | told me to go away | told me to be quiet
- [listen] <me> need to shut up
- [hush] shh | sh | hush | shush | be quiet | keep quiet | quiet please | quiet down | =quiet | =silence | =mute | mute yourself | =stop | =stop it | =stop that | can you stop | stop talking | stop chatting | stop making | no talking | no more talking | not talk
- [hush silent] not now | too loud | keep it down | zip it | =enough | leave me alone | on a call | on the phone | in a meeting | need to focus | let me focus | let me work | let me think | trying to focus | trying to concentrate | volume down
- [hush] =silencio | =callate | =sei still | =tais toi | =chut | 安静 | 静かにして

Rude, to Boop.
- [ouch] fuck you | fuck off | fuck yourself | screw you | piss off | shut it | shup up | =stfu | go away | you suck | hate <you> | not <love> you | not want you | nobody likes you | thanks for nothing | waste of money | waste of space | throw you | unplug you | replace you | you never listen | you are not helping | getting on my nerves | what is wrong with you | not sorry
- [thanks] not be sorry | not say sorry
- [comfort] =not <good> | =not that <good>
- [ouch] you are <bad> | are you <bad> | why are you ... <bad> | you are piece of | you are slow | <you> <bad> | your ... <bad> | <bad> boop | <bad> robot | =<bad> boy | stop being <bad> | that is not nice
- [ouch] what a <bad> | =nerd | =stupid | =idiot | =dumb | =useless | =annoying | =boring | =ugly | =weird | =lame | =pathetic | =eres tonto | =du bist doof

You, sad or worn out, and sad news.
- [no] am i <bad> | do you hate
- [comfort code] am frustrated | =frustrated | <work> died | laptop died | battery died
- [comfort sad] died | dying | passed away | funeral | cancer | hospital | broke up | got fired | laid off | lost my job | lost my <dear> | miss my <dear> | my <dear> is <down> | ran away | put our ... down | put my ... down | yelled at me | a fight with
- [comfort sad] <me> am <down> | am so <down> | <me> feel <down> | <me> feel <bad> | feel like shit | feel like crap | =<down> | been <down> | feeling <down> | feel down | feeling down
- [comfort sad] <me> am <bad> | am <bad> at | <me> look <bad> | <me> was <bad> | <me> suck | <me> messed up | <me> failed | not get the job | <bad> day | <bad> week | rough day | rough week | hard time | nobody likes me | not feel well | not feeling well | feel terrible | need a hug | need help | not do this | not go on | under pressure | much pressure | =triste | estoy triste
- [comfort worn] long day | =what a day | =what a week | <me> am <worn> | so <worn> | =<worn> | been <worn> | eyes are <worn> | <me> lost | lost my | hurts | my ... hurt | headache | have a cold | not sleep | not get much sleep | barely slept | slept badly | need sleep | need a break | need coffee | =too much | is too much | estoy cansado | je suis fatigue | ich bin mude | 疲れた | 我累了

Good news, and a wish for luck. It wins over a swear.
- [listen] passed on
- [dunno] <me> wonder
- [thanks luck] wish me luck | wish us luck | fingers crossed | interview tomorrow | big demo
- [comfort] sit with me | stay with me | keep me company | can you sit with me | can you stay with me | can you keep me company
- [thanks news] damn ... <good> | shit ... <good> | fucking <good> | shit it works | fuck yeah | fuck yes | hell yeah | yay | woohoo | woo hoo | hooray | <good> news | we did it | we did <good> | nailed it | got the job | got a job | got a raise | got into | got engaged | getting married | having a baby | had a baby | said yes | we hit | we made it | i made it | we got | my birthday | is my birthday | it is friday | <good> day ever | on vacation | on holiday | on a date | loved it | loved the | loved my
- [thanks news shipped] <me> shipped | <me> finally shipped | it shipped | =shipped ... | <work> shipped | <work> is shipped | is out the door
- [thanks news] <me> <won> | <me> got <won> | it works | it worked | <work> works | works now | finally works | <me> finally ... | <me> made progress | <me> made <good> progress | <me> finished my | <me> finished the | <me> am <glad> | <me> feel <good> | <work> <won> | <work> is <won> | <work> are <won> | got <won> | it <won> | is <won> | they <won> | went <good> | went well | went through | =<won> | =<won> it | =finally | =all <won> | ran my first | is finally done

Cross with the work, or with anything.
- [comfort code] <work> is ... <bad> | <work> are ... <bad> | <bad> <work> | =this <work> | <work> died | <work> ... <broke> | <work> is ... <hard> | hate <work> | hate this | hate that | <work> is driving me | <work> messed up | ate my changes | taking forever | not trust | still <broke> | not working | not work | nothing works | nothing is working | nothing makes sense | keeps breaking | merge conflicts | <broke> <work> | the <work> is <hard> | for hours | been debugging | not figure | is driving me | give up | out the window | =what the hell | =ugh | ugh ... | =argh | =wtf | =fml | =damn ... | =dammit | =fuck ... | =shit ... | oh no | uh oh | =no luck
- [comfort] <it> is <bad> | <it> is <hard> | was <bad> | were <bad> | are <bad> | is <bad> | is not <good> | not <won> | will not make | went <bad> | <me> <broke> | <me> have <broke> | has <broke> | cancelled | canceled | =<bad> | is <broke> | was <broke> | it <broke> | hate | this sucks | sucks | on fire | killing me | =not <good> | by accident

A joke.
- [dunno] tell me a joke | tell a joke | know a joke | know any jokes | another joke
- [hehe] haha | hehe | lol | lmao | rofl | tickle | silly | joke | joking | hilarious | =gotcha | =boo | knock knock | making me laugh | marry me | <you> are a blob | you look like | eat you | something funny | funny face | than you | 😂 | 🤣

The agents and their work.
- [hello] hey how is it going | hi how is it going | hello how is it going
- [dunno] what are you doing ... tomorrow | what are you doing ... tonight | what happened to you | how long have you | <agent> or <agent>
- [status waiting next] what should i look at | what should i do first | what do i look at | what is next
- [status waiting] who is waiting | what is the question | what is it for | why are you knocking | which one ... need | which one ... needs | which one ... waiting | need me | needs me | need my input | needs my input | need my approval | needs my approval | waiting for me | waiting on me | am i needed | i need to do | i need to look at | i need to approve | what do you need | what does <work> need | what does <work> want | what does it need | what does it want | what do they need | what do they want | ?<any> waiting
- [status limits] limit | limits | usage | quota | how much <agent> ... left
- [status count broke] how many ... <broke> | how many did not make it
- [status count done] how many ... done | how many ... finished | how many <work> <won>
- [status count] how many <agent> | how many are
- [status stretch] how long have i | how long have we | how long am i
- [status you doing] what are you doing | what re you doing | what you doing | whatcha doing | what are you up to | what are you building | what are you working on | what you working on
- [status you] are you working | are you done | your status | is your progress
- [status doing] what is <work> ... doing | what is <work> working on | what is <it> working on | what is <it> doing | what are they doing | what are they working on | what are <work> doing | what is <work> up to
- [status] what about <work> | how about <work>
- [status outcome broke] which one ... <broke> | who <broke> | what <broke> | what went wrong | ?did <any> <broke> | <any> <broke> | ?<any> wrong
- [status outcome] who finished last | who just finished | which one finished last | what finished last | what just finished
- [status outcome done] who ... finished | who is done | which one ... done | which one ... finished | what finished
- [status outcome] ?did <work> ... | ?did <it> ... | ?did <any> ... | ?has <work> ... | ?have <work> ... | =what happened | what did i miss | what happened ... <work> | ?why did it | how did it go | how did <work> go | any news
- [status] ?is ... <work> ... <state> | ?is ... <it> <state> | ?are ... <work> ... <state> | ?is <work> <won> | ?are <work> <won> | ?are <it> <state> | ?are all of them <state> | ?are we <state> | ?is <any> <state> | how is <work> | how are <work> | how long has <work> | how long has it been | how long will it take | how long until | how much longer | what is left | what is taking | what is going on | what is happening | what is it | <any> update | <any> updates | ?<any> <state> | ?<any> happening | are we there | =who is <state> | how far along | how are we doing | when <work> is <state> | when it is <state> | check if <work> | =done | =all done | =status | =status report | =progress | =eta | =update | =still going | how is it going with | where are we
- [status] how is it going

Bye.
- [hello greet] good morning
- [hello] <good> to see you | <good> to be back | <good> to meet you | sorry i am late
- [bye sleep] goodnight | good night | =night | night night | nighty night | nite nite | =gn | to bed | for bed | going to sleep | should sleep | go to sleep | nap time | sleep well | sleep tight | sweet dreams | buenas noches | bonne nuit | gute nacht | buona notte | おやすみ | 晚安 | 잘자
- [bye] bye | goodbye | see you | see ya | =cya | =ttyl | talk to you later | talk later | catch you later | =later | brb | be right back | be back | back in ... | i am off | off to | heading out | heading home | heading to | leaving now | going home | go home | going out | got to run | got to go | =<me> have to go | sorry <me> have to go | =<me> need to go | time to go | going to lunch | grabbing lunch | getting lunch | get coffee | for a walk | for a run | go for a | signing off | logging off | peace out | it for today | done for the day | calling it a day | have a <good> | have fun | while i am gone | not be here | closing my laptop | have a meeting | going to a meeting
- [bye] adios | hasta luego | hasta manana | au revoir | =tschuss | bis morgen | arrivederci | tchau | ate logo | またね | 再见

Sorry.
- [dunno] sorry what
- [thanks sorry] sorry | my bad | apologies | apologize | not mean to | not mean it | just kidding | jk | =oops | forgive me | take it back

Kind words, and how you are.
- [hello asked] how are you | how you doing | how do you do | how is life | how is your day | how have you been | what is up | =sup | =wassup | como estas | que tal | comment ca va | =ca va | wie geht | come stai | 元気 | 你好吗
- [yes] <me> am <good> | <me> am fine | <me> am ok | no thanks | no thank you | thanks but no | <good> thanks | fine thanks | =<good> you
- [thanks loved] love you | love ya | ily | <me> <love> ... you | <me> <love> your | miss you | missed you | =hug | =hugs | a hug | hug me | cuddle | a kiss | be friends | make me happy | make me smile | make me laugh | you cheer me up | growing on me | <glad> you are | ❤ | <3 | 🥰 | te quiero | te amo | je t'aime | ich liebe dich | ti amo | 大好き | 我爱你 | 사랑해
- [thanks praise title] <good> boy | <good> girl | <good> bot | <good> robot | <good> job
- [thanks praise] <good> job | <good> work | <good> one | <good> boop | <good> going | <good> dance | well done | well played | keep it up | proud of you | you did it | <work> is ... <good> | <work> did ... <good> | <work> fixed | love <agent> | <agent> is my
- [thanks thanked] thanks | thank | cheers | appreciate | appreciated | that helped | that helps | gracias | merci | danke | grazie | obrigado | obrigada | arigato | ありがとう | 谢谢 | 고마워
- [thanks praise] <you> are ... <good> | <you> look <good> | <you> did <good> | you are doing <good> | <you> <good> | =such <good> | what a <good> | =<good> | =<it> is <good> | =<it> was <good> | who is <good> | =<it> is <good> at all | =<good> at all | was <good> of you | look at you | you rock | =aww | =wow | high five | gimme five | かわいい | 可爱
- [thanks holiday] merry christmas | happy christmas | happy new year | happy holidays | happy halloween | happy valentine | happy valentines | happy easter | happy thanksgiving
- [thanks] not cry | not be sad | cheer up | not worry | no worries | it is ok | it is okay | it is alright | not your fault | you tried | did your best | hang in there | not mad at you | not angry with you | not angry at you | not hate you | not leaving you | happy <any> | happy birthday

Questions about Boop itself. A yes or a no is true.
- [yes] do you know <agent>
- [dunno] tell me a secret | tell me a story | tell me about | a boy | a girl | do you know | do you think
- [mood cross] are you ... mad | are you ... angry | are you ... cross | are you ... grumpy | are you ... annoyed
- [mood cross sad] are you ... upset
- [mood sad lonely] are you ... sad | are you ... crying
- [mood lonely] are you ... lonely
- [mood happy proud calm] are you ... happy
- [mood proud] are you ... proud
- [hehe] are you real | are you alive
- [no] are you ... human | are you ... person | are you ... robot | are you ... cat | are you ... dog | are you ... spying | are you ... recording | always listening | are you <agent> | are you leaving | are you dead | are you dying | going to die | want to die | are you broken | are you stuck | are you sleeping | are you asleep | are you scared | are you cold | tired of me | can you see | what is wrong | what is the matter | can you code | can you help
- [yes loved] do you <love> | you love me | you like me | you miss me | are we friends | can i pet you | do you forgive me
- [yes] you ok | are you ok | are you there | =are you awake | are you alright | are you listening | are you comfortable | are you having fun | you there | can you hear | can you talk | do you have a name | do you have feelings | do you have friends | do you remember me | do you understand me | do you ... sleep | do you ... dream | is everything ok | did you sleep | been good | want a cookie | want to play | like a cookie | am i <good>
- [yes told] =wave | wave at me | =smile
- [no trick request] =<trick> | =do a <trick> | =<trick> me ... | =<trick> for me | =can you <trick> | =roll over | =spin around | =do a trick | play dead | stop singing

Coming and calling.
- [hello who] your name | what is your name | =who are you | =what are you | what are you called
- [hello greet] =hi | =hey | =hello | =hi there | =hey there | =hello there | =hey you | hello again | =gm | =hiya | =howdy | =heya | =yo | =morning ... | good afternoon | good evening | =afternoon | =evening
- [hello] =boop | =hay | =high boop | long time no see | i am back | just got back | =back | i am home | i am here | =where are you | say hi | saying hi | say hello | my name is | meet my | this is my | anyone home | rise and shine
- [hello] =hola | buenos dias | buenas tardes | =bonjour | =salut | =bonsoir | =coucou | =hallo | guten morgen | guten tag | =ciao | buongiorno | bom dia | =ola | こんにちは | おはよう | 你好 | 早上好 | 안녕

A question that only names a thread of yours is about it.
- [status] ?<thread>

Small answers.
- [listen] =no | =nope | =nah
- [yes] =ok ... | =okay ... | =k | =fine | =right | =exactly | =true | =yes ... | =yep ... | =yeah ... | =yup | =sure ... | =alright ... | =of course | =got it | =makes sense | =sounds <good> | =really | =no way | =wait | go ahead | never mind | nevermind | forget it | one sec | one moment | hold on | lets ... | back to work | am coming | a break | look at this | check this
