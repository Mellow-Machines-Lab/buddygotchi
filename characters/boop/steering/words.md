<!-- What Boop understands of what you say to it: the reply each thing gets. One row is `- [reply tags] phrase | phrase`. The first row with a phrase that's in what you said wins, so the order is the priority: put the special row above the plain one, and what matters most (an order to hush, a death) above what's only polite. Code reads the words by these rules and knows no phrase of its own. Read-only at runtime; the app bundles a copy. The test is `SaidWordsTests`, with real things people say.
How a phrase is found: whole words in order, in lower case, accents off, short forms spelled out by [spell] ("you're" is "you are") and long ones cut ("heyyy" is "hey"). A phrase stays inside one part of what you said, between its marks and the [break] words. The [filler] words are skipped wherever a phrase has none ("so really bad" is "bad").
<set>: any one word of that [set]. ...: up to three other words, or at the end of a phrase, anything. = before a phrase: the whole part is just that. ? before a phrase: only in a question (it ends in ?, or starts with a [question] word). A [said] reply answers what you say, not what you ask: in a part that starts with a question word, its phrase must too. A phrase in no Latin letters is found anywhere.
Not: a [not] word up to three words before a phrase undoes it: "don't hug me" has no "hug me" in it. Before a word of a set that has an [opposite], it turns it into one of the other set: "not bad" is a <good>, "didn't pass" is a <broke>. A phrase may say its own not ("not mad at you").
<work> and <thread> have the names of your open threads: a whole name, or one word of it ("checkout" for checkout-form) that is no ordinary word, which is one in a [set] or in [common].
Replies: yes, no, hello, bye, thanks, ouch (rude to Boop), comfort, hehe (about: its own answer to what it is, on the sign), status (the agents' facts), hush, dunno (a shrug; maybe: a yes or no question), listen (it heard you: "mm-hm"; small: nothing more to say, so no "go on") and mood (yes in one of the moods named, else no).  With no row, a question gets dunno, a few plain words or more listen, and anything shorter or garbled huh ("come again?").
The tags after a reply pick its sign (sign-lines/replies.md) and its recording (`MomentOutput.room`), and its face and what it does to the mood (`RulesDecision.Words.slots`). `when=waiting`: the row counts only while an agent waits for you. silent: no word, only the sign. ouch, after hush: it was rude too, so Boop is hurt and goes quiet. put_off: you put off what waits (`Read.putOff`). request: asked to do something, which Boop turns down; agent, for an agent, and trick. comfort: sad (sad news or a low you: Boop is sad with you), code (cross with the work: Boop is on your side) or worn (tired); only sad makes it sad, and only worn gets a word to slow down. thanks: thanked, praise, title (a name you call it), loved, sorry, luck, news, shipped. yes: loved, told (you told it to). hello: greet (a greeting it may say back), asked (how it is), who (who it is). bye: sleep. status is for `StatusReply`: waiting, next, outcome (how it came out, which alone gets a check's result while an agent works; the rest get how far it is), broke, done, limits, count, stretch, doing, and you (Boop itself, so the agent it sits with). -->

- [set you] you your yourself boop
- [set me] i we me my our us
- [set agent] claude codex agent agents
- [set work] claude codex agent agents test tests build ci deploy deployment pr prod server api code bug branch job run task thread refactor migration
- [set it] it he she they that this everything everyone everybody all one them
- [set any] any anything anyone anybody something someone
- [set state] done finished ready working running going waiting stuck busy thinking broken failing passing ok frozen hung alive
- [set good] good great nice cool awesome amazing perfect lovely sweet cute cutie adorable smart clever brilliant genius beautiful pretty wonderful fantastic excellent best favorite favourite helpful kind funny hilarious soft fun lifesaver sweetheart legend
- [set bad] bad badly stupid dumb idiot useless worthless ugly annoying boring awful terrible horrible worst weird creepy lame crap crappy garbage trash pathetic loser moron ridiculous nerd lazy rude mean weirdo brat terribly
- [set tease] weird weirdo nerd dork goofball goof rascal menace gremlin ridiculous dramatic
- [set glad] happy glad proud excited thrilled relieved
- [set down] sad worried lonely alone sick ill upset crying depressed burned burnt scared confused hurt heartbroken stuck miserable unwell angry mad behind
- [set version] it release version update beta app site 0 1 2 3 4 5 6 7 8 9
- [set worn] tired exhausted sleepy drained hungry bored cold stressed anxious nervous terrified petrified panicking frazzled overwhelmed
- [set dear] mom mum dad mother father grandma grandpa grandmother grandfather brother sister wife husband son daughter partner boyfriend girlfriend family friend baby dog cat pet kid kids
- [set won] shipped merged passed passing passes fixed approved launched won promoted accepted solved released deployed green nailed pass ship win
- [set broke] broke broken breaks breaking fail failed fails failing crashed crashes cancelled canceled rejected deleted down red slow
- [set hard] hard slow tough confusing frustrating painful nightmare
- [set love] love like adore appreciate miss missed trust
- [set trick] dance sit sing spin jump flip paw fetch backflip roll
- [set do] fix run write commit push open close send set remind play turn order google book cancel kill pause restart delete translate add
- [set say] approve accept allow deny reject
- [opposite] good bad | glad down | won broke
- [common] with from into onto over under about make makes made making work works write read check look show page pages site file files name names list home main next last first more less many some other than then them these those there here your take give need want know think find move view text line lines part start started finish finished time times week year word words week change update updates improve create clean speed rename review plan plans idea ideas issue issues error errors problem question better best back only every same thing things stuff cannot could would should
- [filler] so really very just a an the too quite still yet always all today tonight now please kinda such much again ever actually pretty even do nearly been being boop buddy mate pal little guy dude friend already almost totally super fucking damn finally hey hi hello um uh oh
- [question] what who whose where when why how which will would is are am can could do does did should has have any
- [said] thanks comfort ouch hello bye
- [not] not no never
- [break] but | because | and i | and we | and you
- [spell] 'm = am | 're = are | 's = is | 've = have | 'll = will | 'd = would | n't = not | can't = can not | won't = will not | let's = lets
- [spell] which ones = which one | im = i am | youre = you are | ur = you are | u = you | r = are | dont = do not | doesnt = does not | didnt = did not | isnt = is not | cant = can not | cannot = can not | wont = will not | whats = what is | hows = how is | whos = who is | thats = that is | its = it is | ive = i have | plz = please | pls = please | waht = what | goin = going | gonna = going to | gotta = got to | wanna = want to | your so = you are so | your the = you are the | okay = ok | all right = alright | gimme = give me | goddammit = god damn it | goddamn = god damn | quieter = quiet | kind of = kinda | sort of = kinda
- [spell] luv = love | thx = thanks | thnaks = thanks | thakns = thanks | ty = thanks | tysm = thanks | sory = sorry | srry = sorry | tierd = tired | exausted = exhausted | helo = hello | hllo = hello | goodnite = goodnight | mornin = morning | mourning = morning | be quite = be quiet | byee = bye

Acting for an agent, or a chore: Boop does neither.
- [status waiting when=waiting] =what | =who | ?=yes | what now | what does <it> want | what does <it> need | what is <it> want | what is <it> about | what is <it> asking | what did <it> ask | what do i do | what should i do | supposed to do | what do you want | =which one | which one is it | which one wants | which one first | which one do i | what <it> wants | what <it> needs | who is it | who is asking | which one is that | who is that | =ok which one | =what is wrong | =what is up | is it important | the hold up
- [yes when=waiting] i approved | i answered | i allowed | i did it
- [yes silent put_off when=waiting] not now | not yet | =later | in a minute | in a sec | in a second | i am busy | am on it | =on it | =coming | am coming | one sec | one second | one moment | one minute | =wait | hold on | hang on | give me a minute | give me a sec | give me a second | just a second | five minutes | ten minutes | =ok stop | =ok coming | i see it | =i saw | i heard you | =i know ... | yes i know | yeah i know | ok i know | stop knocking | stop asking | stop bugging me | looking at it | will look | will do it | get to it | have to wait | can wait | leave me alone | leave me be
- [bye when=waiting] see you | goodbye | bye | good night | goodnight | i am off | done for today | heading out
- [no agent request when=waiting] =<do> <it> | =do it | =ship it | =merge it | =deploy it | =go ahead | =go for it | =go | =let it | =approved | =yes thanks | =yes thank you | =yes it is ok | =yeah it is ok | =no | =nope | =nah | =no thanks | do not do <it> | no do not do <it>
- [no agent request] say sorry to <agent> | say sorry to him | say sorry to her | say sorry to them | tell <agent> | tell <it> | tell him | tell her | tell them | ask <agent> | say yes | press yes | click yes | hit yes | hit enter | press enter | press the button | push the button | hit the button | click the button | press <say> | click <say> | hit <say> | =<say> | =<say> <it> ... | <say> <it> for me | can you <say> | stop <agent> | stop <work> | let him do it | let it run | answer it for me | let <it> do it | can you answer <it>
- [hush silent] turn it down | turn down | volume down | lower your voice | lower the volume | not so loud | less noise | a bit quiet | be more quiet | give it a rest | cut it out | pipe down | talk too much | not disturb | not bother me | not interrupt me | leave me be | phone is ringing | stop yelling | stop shouting | stop screaming | trying to work | not concentrate | bugging me | bothering me | am recording
- [no request] =<do> ... | =deploy it | =deploy this | =deploy the ... | =merge it | =merge this | =merge the ... | can you <do> | can you call | could you <do> | write me | write my | =search for ... | =search the ... | can you search | need you to | you do it | do it for me | you decide | handle <it> | deal with <it> | take care of <it> | sort it out | make me a coffee | ship it for me

A hush, and its end.
- [status] let me know when | tell me when | wake me ... when | <thread> limit | <thread> limits | <thread> usage | <thread> quota
- [yes] not quiet | not be quiet | =not stop | you can talk | can speak | can make noise | talk to me | say something | =unmute | =speak | wake up | call is over | done with my call
- [hush silent ouch] shut up <you> | =shut up | hey shut up | and shut up | can you shut up | will you shut up | would you shut up | =shut up for ... | =shut up sec | =shut up minute
- [comfort] told me to shut up | told me to go away | told me to be quiet
- [listen] <me> need to shut up
- [hush] shh | tone it down | sh | hush | shush | be quiet | keep quiet | quiet please | quiet down | =quiet | =silence | =mute | mute yourself | =stop | =stop it | =stop that | can you stop | stop talking | stop chatting | stop making | no talking | no more talking | not talk | =not a word ... | not another word | =do not say anything ... | =do not say a word ...
- [hush silent] not now | too loud | keep it down | zip it | =enough | leave me alone | on a call | on the phone | in a meeting | need to focus | let me focus | let me work | let me think | trying to focus | trying to concentrate
- [hush] silencio | callate | sei still | sei ruhig | =ruhe ... | halt die klappe | tais toi | =chut ... | ta gueule | zitto | fais moins de bruit | 安静 | 闭嘴 | 别吵 | 静かに | うるさい | 黙って | 조용히 | 시끄러워

Rude, to Boop. A fond tease is no rude word: only a plain one hurts.
- [thanks loved] =love you ...
- [ouch] fuck you | fuck off | fuck yourself | screw you | piss off | shut it | shup up | =stfu | go away | get lost | you suck | hate <you> | not <love> you | not want you | nobody likes you | thanks for nothing | waste of money | waste of space | throw you | unplug you | replace you | you never listen | you are not helping | getting on my nerves | what ... wrong with you | not sorry
- [thanks] not be sorry | not say sorry
- [comfort] =not <good> | =not that <good>
- [thanks praise] are not you ... <good> | <agent> is on fire | <agent> are on fire | you are on fire
- [hehe] you are <tease> | you are being <tease> | <you> <tease> | you big <tease> | you absolute <tease> | are you <tease> | what a <tease> | =<tease> | haha you are <bad> | lol you are <bad> | you are <bad> haha | you are <bad> lol
- [ouch] you are <bad> | are you <bad> | why are you ... <bad> | you are piece of | you are slow | <you> <bad> | your ... <bad> | <bad> boop | <bad> robot | <bad> blob | =<bad> boy | stop being <bad> | that is not nice | what a <bad> | =stupid | =idiot | =dumb | =useless | =annoying | =boring | =ugly | =lame | =pathetic | =eres tonto | =du bist doof | nobody asked you | you had one job

You, sad or worn out, and sad news. A wish for luck stands above your nerves.
- [no] am i <bad> | do you hate | is it my fault | was it my fault | is this my fault | was that my fault | ?=my fault | did i break <it> | did i mess up | did i mess <it> up | was that me
- [comfort code] am frustrated | <work> ... gave up | =frustrated | <work> died | laptop died | battery died
- [comfort sad] died | dying | passed away | funeral | cancer | hospital | broke up | got fired | laid off | lost my job | lost my <dear> | miss my <dear> | my <dear> is <down> | ran away | put our ... down | put my ... down | yelled at me | a fight with
- [thanks sorry] sorry that was | sorry i was | <bad> of me | <bad> to you | i snapped | mean it nicely | mean that nicely | mean it in a good way
- [comfort sad] <me> am <down> | am so <down> | <me> feel <down> | <me> feel <bad> | feel like shit | feel like crap | =<down> | been <down> | feeling <down> | feel down | feeling down
- [comfort sad] <me> am <bad> | am <bad> at | <me> look <bad> | <me> suck | <me> messed up | <me> failed | not get the job | <bad> day | <bad> week | rough day | rough week | hard time | nobody likes me | not feel well | not feeling well | feel terrible | need a hug | need help | not do this | not go on | under pressure | much pressure | =triste | estoy triste | am not ok | want to cry | i bombed | getting sick | 难过 | my <dear> hates me | everyone hates me | feel like a failure | forgot my birthday | forgot about me | got rejected | turned me down | want to quit
- [thanks luck] wish me luck | wish us luck | fingers crossed | cross your fingers | interview tomorrow | exam tomorrow | presentation tomorrow | interview in | exam in | presentation in | big demo
- [comfort worn] want to go home | long day | =what a day | =what a week | <me> am <worn> | so <worn> | =<worn> | been <worn> | eyes are <worn> | hurts | my ... hurt | headache | have a cold | getting a cold | can not focus | not sleep | not slept | freaking out | <me> am screwed | <me> are screwed | not get much sleep | barely slept | need sleep | need a break | need coffee | =too much | is too much | estoy cansado | je suis fatigue | ich bin mude | 疲れた | 我累了 | 好累啊 | 我好累 | 힘들어 | falling asleep | slept <bad> | wiped out | feel <worn> | feeling <worn> | my <dear> is <worn>

Good news. It wins over a swear.
- [listen] passed on
- [dunno] <me> wonder
- [comfort] <me> spilled | running late | hates me | sit with me | stay with me | keep me company | can you sit with me | can you stay with me | can you keep me company
- [thanks praise] proud of you
- [thanks news] <me> am on fire | <me> are on fire | he is on fire | she is on fire | they are on fire | team is on fire | day is on fire | today is on fire | phew | whew | that was close | damn ... <good> | shit ... <good> | fucking <good> | shit it works | fuck yeah | fuck yes | hell yeah | yay | woohoo | woo hoo | hooray | <good> news | we did it | we did <good> | nailed it | got the job | got a job | got a raise | got into | got engaged | getting married | having a baby | had ... baby | said yes | we hit | we made it | i made it | we got | my birthday | is my birthday | it is friday | <good> day ever | on vacation | on holiday | on a date | loved it | loved the | loved my | new job | personal best | new record | expecting a baby | it is a boy | it is a girl
- [thanks news shipped] <me> shipped | <me> finally shipped | it shipped | =shipped ... | <work> shipped | <work> is shipped | is out the door | =<version> is live | went live | we are live | =<version> is out
- [thanks news] <me> <won> | <me> got <won> | it works | it worked | <work> works | works now | finally works | <me> finally ... | <me> made progress | <me> made <good> progress | <me> finished my | <me> finished the | <me> am <glad> | <me> feel <good> | <work> <won> | <work> is <won> | <work> are <won> | got <won> | it <won> | is <won> | they <won> | went <good> | went well | went through | =<won> | =<won> it | =finally | =all <won> | ran my first | is finally done | finally working | =it is working | got it working | works again | it runs | go green | went green | we closed the | won the

Cross with the work, or with anything.
- [comfort code] <work> is ... <bad> | <work> are ... <bad> | <bad> <work> | =this <work> | <work> died | <work> ... <broke> | <work> is ... <hard> | hate <work> | hate this | hate that | <work> is driving me | <work> messed up | ate my changes | taking forever | not trust | still <broke> | not working | not work | nothing works | nothing is working | nothing makes sense | keeps breaking | merge conflict | merge conflicts | not find the bug | <broke> <work> | the <work> is <hard> | for hours | been debugging | not figure | is driving me | give up | out the window | what the hell | what the fuck | what the heck | are you kidding me | =ugh | ugh ... | =argh | =wtf | =fml | =damn ... | =dammit | =fuck ... | =shit ... | oh no | uh oh | =no luck | =god damn ... | for fuck's sake | bloody hell | =fucking ... | son of a bitch | =jesus christ | =not again | =oh come on | =seriously | is hopeless | is this a joke | <work> is a joke | lose my mind | losing my mind | who wrote this
- [thanks sorry] =sorry | =i am sorry
- [comfort] <it> is <bad> | <it> is <hard> | was <bad> | were <bad> | are <bad> | is <bad> | is not <good> | not <won> | will not make | went <bad> | <me> <broke> | <me> have <broke> | has <broke> | cancelled | canceled | =<bad> | is <broke> | was <broke> | it <broke> | hate | this sucks | sucks | on fire | killing me | yikes | sigh | was a disaster | =not <good> | by accident | <me> lost | lost my | going wrong | <me> was <bad>

A joke.
- [hehe about joke] tell me a joke | tell a joke | know a joke | know any jokes | another joke
- [yes] want to hear | can i tell you | can i ask you | can i ask <any> | can i ask a question | may i ask | guess what
- [hehe] haha | hehe | lol | lmao | rofl | tickle | silly | joke | joking | hilarious | =gotcha | =boo | knock knock | making me laugh | marry me | <you> are a blob | you look like | eat you | something funny | funny face | than you | 😂 | 🤣

The agents and their work.
- [hello] hey how is it going | hi how is it going | hello how is it going
- [dunno] is <it> going to | what is <it> about | what are you doing ... tomorrow | what are you doing ... tonight | what happened to you | how long have you | <agent> or <agent>
- [status waiting next] what should i look at | what should i do first | what do i look at | <any> i should look at | <any> i should check | which one do i ... first | what is next
- [status waiting] who is waiting | what is the question | what is it for | why are you knocking | which one ... need | which one ... needs | which one ... waiting | which one ... asking | which <work> is asking | need me | needs me | need my input | needs my input | need my approval | needs my approval | waiting for me | waiting on me | am i needed | i need to do | i need to look at | i need to approve | what do you need | what does <work> need | what does <work> want | what does it need | what does it want | what do they need | what do they want | ?<any> waiting | who wants me
- [status limits] limit | limits | usage | quota | how much <agent> ... left
- [status count broke] how many ... <broke> | how many did not make it
- [status count done] how many ... done | how many ... finished | how many <work> <won>
- [status count] how many <agent> | how many are
- [status stretch] how long have i | how long have we | how long am i
- [status you doing] what are you doing | what re you doing | what you doing | whatcha doing | what are you up to | what are you building | what are you working on | what you working on
- [status you] are you working | are you done | your status | is your progress
- [status doing] what is <work> ... doing | what is <work> working on | what is <it> working on | what is <it> doing | what are they doing | what are they working on | what are <work> doing | what is <work> up to | what is <it> up to
- [status] what about <work> | how about <work> | how is the work | how is work going
- [status outcome broke] which one ... <broke> | who <broke> | what <broke> | what went wrong | ?did <any> <broke> | ?did <any> break | <any> <broke> | <any> failure | <any> failures | <any> error | <any> errors | ?<any> wrong
- [status outcome] who finished last | who just finished | which one finished last | what finished last | what just finished | which one was that | which one was it | which one is that | which <work> was that | which <work> is that | who was that | was that <thread> | =which one | =wait which one
- [status outcome done] who ... finished | who is done | which one ... done | which one ... finished | what finished
- [status] ?did <work> ... finish | ?did <it> ... finish | ?did the <do> ... finish | ?has <work> ... <state> | ?has <it> ... <state> | ?have <work> ... <state>
- [yes loved] are we good | are we ok | are we cool
- [status outcome] ?did <work> ... | ?did <it> ... | ?did <any> ... | ?did the <do> ... | ?did you ... <work> | ?is <it> <won> | ?are <it> <won> | ?is <it> <broke> | ?are <it> <broke> | ?has <work> ... | ?have <work> ... | =what happened | what did i miss | what have i missed | did i miss <any> | have i missed <any> | what happened ... <work> | ?why did it | how did it go | how did <work> go | any news | =anything new ... | is there anything new | <any> i should know | ?did we break ... | ?<any> of them <broke> | ?has <it> <broke> | ?has <work> <broke>
- [status] ?is ... <work> ... <state> | ?is ... <it> <state> | ?are ... <work> ... <state> | ?is <work> <won> | ?are <work> <won> | ?are <it> <state> | ?are all of them <state> | ?are we <state> | ?is <any> <state> | how is <work> | how are <work> | how long has <work> | how long has it been | how long will <it> take | how long until | how much longer | what is left | what is taking | what is going on | what is happening | what is it | status update | =what is the status | give me an update | any progress | any luck | rundown | catch me up | fill me in | who is working | who is busy | almost there | nearly there | where is it at | how far is <it> | how far is <work> | how many steps | how many tasks | how many more | which <agent> | which one is <state> | which one are <state> | which one <state> | anything happen | <any> update | <any> updates | ?<any> <state> | ?<any> happening | are we there | =who is <state> | who is running | how much is left | what step | what is up with <thread> | what is wrong with <thread> | how far along | how are we doing | when <work> is <state> | when it is <state> | check if <work> | =done | =all done | =status | =status report | =progress | =eta | =update | =still going | how is it going with | where are we | how is it going | how is <it> looking | how is <it> coming | how is <it> doing | how are they doing | how are things | ?<any> of them <state>

Bye.
- [hello greet] good morning
- [hello] <good> to see you | <good> to be back | <good> to meet you | sorry i am late
- [bye sleep] goodnight | good night | =night ... | night night | nighty night | nite nite | =gn | to bed | for bed | going to sleep | should sleep | go to sleep | nap time | sleep well | sleep tight | sweet dreams | buenas noches | bonne nuit | gute nacht | buona notte | おやすみ | 晚安 | 잘자
- [bye] bye | goodbye | see you | see ya | =cya | =ttyl | talk to you later | talk later | catch you later | =later | brb | be right back | be back | back in ... | i am off | off to | heading out | popping out | heading home | heading to | leaving now | going home | =go home | need to go home | time to go home | going out | got to run | got to go | =<me> have to go | sorry <me> have to go | =<me> need to go | time to go | going to lunch | grabbing lunch | getting lunch | =lunch | =coffee | lunch time | =lunchtime | dinner time | coffee time | break time | get coffee | for a walk | for a run | go for a | signing off | logging off | peace out | it for today | done for the day | calling it a day | have a <good> | have fun | while i am gone | not be here | closing my laptop | have a meeting | going to a meeting | am out of here | getting out of here | =i am out | =i am leaving | done for today | catch you tomorrow | =laters | adios | hasta luego | hasta manana | au revoir | =tschuss | bis morgen | arrivederci | tchau | ate logo | またね | 再见

Sorry.
- [dunno] sorry what
- [thanks sorry] sorry | my bad | apologies | apologize | not mean to | not mean it | not mean that | just kidding | jk | =oops | forgive me | take it back

Kind words, and how you are.
- [hello asked] how was your day | how was your night | how was your weekend | =what is new | =how do you feel | how are you | how you doing | how do you do | how is life | how is your day | how have you been | what is up | =sup | =wassup | como estas | que tal | comment ca va | =ca va | wie geht | come stai | 元気 | 你好吗
- [yes] <me> am <good> | <me> am fine | <me> am ok | no thanks | no thank you | thanks but no | <good> thanks | fine thanks | =<good> you
- [thanks loved] love you | love ya | ily | <me> <love> ... you | <me> <love> your | miss you | missed you | =hug | =hugs | a hug | hug me | cuddle | a kiss | be friends | make me happy | make me smile | make me laugh | you cheer me up | growing on me | <glad> you are | ❤ | <3 | 🥰 | te quiero | te amo | je t'aime | ich liebe dich | ti amo | 大好き | 我爱你 | 사랑해 | loves you | likes you | make my day
- [thanks praise title] <good> boy | <good> girl | <good> bot | <good> robot | <good> job
- [thanks praise] <good> job | <good> work | <good> one | <good> boop | <good> going | <good> dance | well done | well played | keep it up | you did it | <work> is ... <good> | <work> did ... <good> | <work> fixed | love <agent> | <agent> is my
- [thanks thanked] thanks | thank | =ta | cheers | appreciate | appreciated | that helped | that helps | gracias | merci | danke | grazie | obrigado | obrigada | arigato | ありがとう | 谢谢 | 고마워 | is kind of you
- [thanks praise] <you> are ... <good> | <you> look <good> | <you> did <good> | boop is <good> | you are doing <good> | <you> <good> | =such <good> | =<good> thing | what a <good> | =<good> | =<it> is <good> | =<it> was <good> | who is <good> | =<it> is <good> at all | =<good> at all | was <good> of you | look at you | you rock | =aww | =wow | high five | gimme five | かわいい | 可爱
- [thanks news] is so <good> | are so <good>
- [thanks holiday] merry christmas | happy christmas | happy new year | happy holidays | happy halloween | happy valentine | happy valentines | happy easter | happy thanksgiving | happy friday | happy weekend | happy monday
- [thanks] <me> brought you | not cry | not be sad | cheer up | not worry | no worries | it is ok | it is alright | not your fault | you tried | did your best | hang in there | not mad at you | not angry with you | not angry at you | not hate you | not leaving you | happy <any> | happy birthday | congrats | congratulations | bless you

Questions about Boop itself. A yes or a no is true.
- [yes] do you know <agent>
- [hehe about made] made of | what kind of animal | what animal are you
- [hehe about food] do you eat | did you eat | you hungry | favorite food | favourite food
- [hehe about age] how old are you | your birthday | when were you born
- [hehe about skills] what can you do | what do you do | are you good at | your job
- [hehe about home] where do you live | where are you from | where do you come from
- [hehe about kind] are you ... boy | are you ... girl | are you ... ai
- [hehe about favorite] your favorite | your favourite
- [hehe about thoughts] you thinking | your thoughts | you dream about
- [hehe about family] you have ... <dear> | your <dear>
- [hehe about story] tell me a story | tell a story
- [dunno] tell me a secret | tell me about | do you know | do you think
- [mood cross] are you ... mad | are you ... angry | are you ... cross | are you ... grumpy | are you ... annoyed
- [mood cross sad] are you ... upset
- [mood sad lonely] are you ... sad | are you ... crying
- [mood lonely] are you ... lonely
- [mood happy proud calm] are you ... happy
- [mood calm happy focused proud sad lonely] are you ... proud
- [hehe] are you real | are you alive
- [mood calm happy focused proud] you ok | you alright
- [mood cross sad lonely] =what is wrong | what is the matter | did i do something | did i upset you | did i hurt
- [yes] are you ... slime | are you ... blob | are you a pet | are you <good> | are you busy | want a snack | will you be here | did you have a <good> | did you have fun
- [no] are you ... human | are you ... person | are you ... robot | are you ... cat | are you ... dog | are you ... spying | are you ... recording | do you record | do you spy | are you ... watching me | do you watch me | always listen | always listening | are you <agent> | are you leaving | are you dead | are you dying | going to die | want to die | are you broken | are you stuck | are you sleeping | are you asleep | are you scared | are you <worn> | 你累 | 你好累 | tired of me | can you see | can you code | can you help | more than me | are you a | are you an | are you jealous | are you drunk
- [yes loved] do you <love> | you love me | you like me | you miss me | are we friends | can i pet you | do you forgive me | want to be ... friends | want to be ... friend | be my ... friend | do you get lonely
- [no] listening ... time | recording ... time
- [yes] are you there | =are you awake | are you listening | are you comfortable | are you having fun | you there | can you hear | can you talk | =can you jump | =can you hop | =can you bounce | do you have a name | do you have feelings | do you have friends | do you remember me | do you understand me | do you ... sleep | do you ... dream | is everything ok | did you sleep | been good | am i doing ok | am i doing <good> | want a cookie | want to play | like a cookie | am i <good>
- [yes told] =wave | wave at me | =smile
- [no trick request] =<trick> | =<trick> a song | =<trick> us a song | =can you <trick> a song | =do a <trick> | =<trick> me ... | =<trick> for me | =can you <trick> | =roll over | =spin around | =do a trick | do a trick | show me a trick | play dead | stop singing

Coming and calling.
- [hello who] your name | what is your name | =who are you | =what are you | what are you called
- [hello greet] =hi | =hey | =hello ... | =hi there | =hey there | =hey you | hello again | =gm | =hiya ... | =howdy | =heya | =yo | =morning ... | good afternoon | good evening | =afternoon | =evening | =hi everyone | =hey everyone
- [hello] =boop | =hay | =high boop | long time no see | i am back | just got back | =back | i am home | i am here | =where are you | say hi | saying hi | say hello | my name is | meet my | this is my | anyone home | rise and shine | =back from ... | guess who is back | =hola ... | buenos dias | buenas tardes | =bonjour ... | =salut ... | =bonsoir | =coucou | =hallo ... | guten morgen | guten tag | =ciao ... | buongiorno | bom dia | =ola | こんにちは | おはよう | 你好 | 早上好 | 안녕

A question that only names a thread of yours is about it.
- [status] ?<thread>

Small answers. While an agent waits, a yes with nothing else in it is for the agent: its row stands down here, so "ok shh" and "sure, I love you" are read for the rest first.
- [listen small] calm down | settle down | =relax | =chill | chill out | =easy | easy there | take it easy | never mind | nevermind | nvm | forget it | =no | =nope | =nah | =no no ... | =maybe | =same | =whatever | =oh well | fair enough | =interesting | me too | me neither
- [yes silent put_off when=waiting] =yeah yeah | =ok ok | =alright alright
- [no agent request when=waiting] =yes ... | =yep ... | =yeah ... | =yup ... | =sure ... | =ok ... | =k | =fine | =alright ... | =go ahead ...
- [yes] =ok ... | =k | =fine | =right | =exactly | =true | =yes ... | =yep ... | =yeah ... | =yup | =sure ... | =alright ... | =of course | =got it | =makes sense | =sounds <good> | =really | =no way | =wait | go ahead | one sec | one moment | hold on | lets ... | back to work | am coming | a break | look at this | check this


A question none of the rows know, that a yes or a no would answer.
- [dunno maybe] ?=is ... | ?=are ... | ?=am ... | ?=was ... | ?=will ... | ?=would ... | ?=should ... | ?=could ... | ?=can ... | ?=does ... | ?=do i ... | ?=do we ... | ?=do they ... | ?=has ... | ?=have ...