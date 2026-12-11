# Translations to review

The app's own texts that have no PhoneBox translation were machine-translated when localization was built. These are the ones the
translator was not sure of: ambiguous English, jargon, grammar (plurals, gender) or free renderings of quotes. Each
row shows the English key, the text now in `App/Resources/Localizable.xcstrings` (or `InfoPlist.xcstrings`) and why
it is doubtful. Fix one with `Tools/l10n/l10n.py apply` (see AGENTS.md › Localization).
The 53 texts added later for All Computers were translated the same way and are not listed here; review them too
(item O-2 in [pending-validation.md](pending-validation.md)).

## tr (16)

| English | Translation | Why |
| --- | --- | --- |
| Up | Yükleme | Network upload rate label; rendered as "Yükleme" (upload) rather than literal "Yukarı". |
| Down | İndirme | Network download rate label; rendered as "İndirme". |
| up %@ | %@ süredir açık | Uptime fragment in subtitle; rendered "%@ süredir açık". |
| Effort | Efor | AI session reasoning-effort field; "Efor" may read odd, alternative "Çaba". |
| Answering at | Yanıt veren adres | Label for the address currently answering; rendered "Yanıt veren adres". |
| Makes %@ your pick | %@ bilgisayarını seçiminiz yapar | Accessibility hint; grammar "%@ bilgisayarını seçiminiz yapar" is a bit awkward. |
| Dial | Kadran | Accessibility label for a rotary knob in the app console; "Kadran" chosen. |
| The computer did not arm this. | Bilgisayar bunu hazırlamadı. | Power command arming (two-step confirm); "hazırlamadı" chosen. |
| Hold ended on the computer. Press again to talk. | Bilgisayarda basılı tutma sona erdi. Konuşmak için yeniden basın. | Push-to-talk lease ("hold") ended; "basılı tutma" may not be the best term. |
| Send to | Hedef | Section header in Share extension; rendered "Hedef". |
| Pet, %@ | Evcil hayvan, %@ | Virtual pet widget accessibility label with mood; mood string itself is not localized here. |
| Waste no more time arguing what a good man should be. Be one. | İyi bir insanın nasıl olması gerektiğini tartışarak daha fazla zaman harcama. İyi bir insan ol. | Quote translation, freely rendered. |
| What stands in the way becomes the way. | Yolu tıkayan şey yolun kendisi olur. | Marcus Aurelius quote, freely rendered. |
| changes | değişiklik | GitHub review state "changes requested"; rendered "değişiklik". |
| Fixed | Sabit | OBS transition duration that cannot be changed; rendered "Sabit". |
| Pinning | Sabitleme | Row label for Guided Access pinning state; "Sabitleme". |

## de (17)

| English | Translation | Why |
| --- | --- | --- |
| Pinning | Fixieren | Status row for app pinning / Guided Access; chose 'Fixieren' |
| Stale | Veraltet | Host status (data old); 'Veraltet' chosen |
| Down | Down | Network download rate label; kept English 'Down' as common in German UIs |
| Up | Up | Network upload rate label; kept English 'Up' |
| Effort | Aufwand | AI reasoning effort level; 'Aufwand' may not match Claude Code's German term |
| This turn | Dieser Durchgang | AI agent conversation turn; 'Dieser Durchgang' is a guess |
| Turn ended | Durchgang beendet | AI agent turn; 'Durchgang beendet' is a guess |
| Timing | Zeit | Section header in AI session details; translated as 'Zeit' |
| Dial | Drehregler | Accessibility label of a rotary control in App console; 'Drehregler' |
| The computer did not arm this. | Der Computer hat dies nicht scharf geschaltet. | Power command two-step arm/confirm; 'scharf geschaltet' may sound odd |
| Talking | Sprechen | Push-to-talk state; 'Sprechen' |
| , deafened | , taub geschaltet | Discord 'deafened' state; German Discord uses 'Ton aus'/'taub geschaltet' — unsure |
| Package power | Package-Leistung | CPU package power; 'Package-Leistung' is jargon |
| Go Now | Jetzt wechseln | Button in page-switch countdown; 'Jetzt wechseln' rather than literal |
| Fixed | Fest | OBS transition duration that cannot be changed; 'Fest' |
| The best way out is always through. | Der beste Ausweg ist immer der Weg hindurch. | Quote; no standard German rendering |
| %@ d | %@ T | Uptime days abbreviation 'T' |

## fr (13)

| English | Translation | Why |
| --- | --- | --- |
| Pinning | Épinglage | Status row for app pinning / Guided Access; 'Épinglage' |
| Stale | Obsolète | Host status (data old); 'Obsolète' |
| Down | Réception | Network download rate label; 'Réception' |
| Up | Envoi | Network upload rate label; 'Envoi' |
| This turn | Ce tour | AI agent turn; 'Ce tour' is a guess |
| Turn ended | Tour terminé | AI agent turn; 'Tour terminé' is a guess |
| Dial | Molette | Accessibility label of a rotary control; 'Molette' |
| The computer did not arm this. | L’ordinateur ne l’a pas armé. | Power arm/confirm; 'armé' may sound odd |
| , muted | , micro coupé | Discord muted (mic) vs deafened; used 'micro coupé' / 'son coupé' |
| Package power | Puissance du package | CPU package power jargon |
| Uptime | Disponibilité | 'Disponibilité' is the usual term but may read oddly; alternative 'Temps de fonctionnement' is too long |
| The best way out is always through. | La meilleure façon de s’en sortir est toujours de passer à travers. | Quote; no standard French rendering |
| Stage | Conférence | Discord's French UI term may be 'Conférence' or 'Stage'; unsure |

## es (11)

| English | Translation | Why |
| --- | --- | --- |
| Pinning | Fijación | Status row for app pinning / Guided Access; 'Fijación' |
| Stale | Desactualizado | Host status (data old); 'Desactualizado' |
| Kept on | Siempre encendida | Screen keep-awake status; 'Siempre encendida' (screen = feminine) |
| This turn | Este turno | AI agent turn; 'Este turno' is a guess |
| Turn ended | Turno terminado | AI agent turn; 'Turno terminado' is a guess |
| Dial | Rueda | Accessibility label of a rotary control; 'Rueda' |
| The computer did not arm this. | El ordenador no lo ha preparado. | Power arm/confirm; 'preparado' loses the 'armed' nuance |
| , deafened | , ensordecido | Discord Spanish uses 'ensordecido'; unsure |
| Package power | Potencia del paquete | CPU package power jargon |
| The best way out is always through. | La mejor salida es siempre atravesarlo. | Quote; no standard Spanish rendering |
| happy | contenta | pet moods use feminine forms (mascota) to match existing 'idle' = 'inactiva' |

## it (14)

| English | Translation | Why |
| --- | --- | --- |
| Pinning | Blocco app | "Pinning" (Guided Access row) rendered as "Blocco app"; unsure of best label |
| Page held | Pagina fissata | "Page held" = page kept by user, rendered "Pagina fissata" |
| Hold ended on the computer. Press again to talk. | Pressione terminata sul computer. Premi di nuovo per parlare. | push-to-talk hold/lease ended; "Pressione terminata" may read oddly |
| Hold ended. | Pressione terminata. | same as push-to-talk hold ended |
| resetting | in azzeramento | quota "resetting" rendered "in azzeramento" |
| in flight | in corso | llama-swap "in flight" requests rendered "in corso" |
| power off soon | spegnimento a breve | charge guard: power will be cut soon; "spegnimento a breve" ambiguous |
| Ducking on | Ducking attivo | "Ducking" kept as English jargon (upstream does the same) |
| Dial | Manopola | accessibility label of rotary dial, "Manopola" |
| The computer did not arm this. | Il computer non l’ha armato. | "arm" power command (two-step confirm), "armato" literal |
| The best way out is always through. | La via d’uscita migliore è sempre attraversare. | Frost quote, free rendering |
| Deleted code is debugged code. | Il codice cancellato è codice senza bug. | joke quote, free rendering ("senza bug") |
| The addresses could not be saved in the Keychain (%@). | Impossibile salvare gli indirizzi nel portachiavi (%@). | Keychain = "portachiavi" (lowercase) |
| happy | felice | pet moods use feminine forms to match existing 'idle' = 'inattiva' |

## pt-PT (11)

| English | Translation | Why |
| --- | --- | --- |
| The addresses could not be saved in the Keychain (%@). | Não foi possível guardar os endereços no porta-chaves (%@). | Keychain rendered "porta-chaves" |
| Pinning | Fixação | "Pinning" rendered "Fixação" |
| Hold ended on the computer. Press again to talk. | A transmissão terminou no computador. Prima novamente para falar. | push-to-talk hold ended rendered as "transmissão" |
| Hold ended. | Transmissão terminada. | push-to-talk hold ended rendered as "transmissão" |
| resetting | a repor | quota "resetting" rendered "a repor" |
| power off soon | desliga em breve | charge guard: power will be cut soon; "desliga em breve" |
| , deafened | , sem som | Discord "deafened" rendered ", sem som" (no pt-PT Discord term) |
| No running containers (%@ stopped). | Nenhum contentor em execução (%@ parados). | Docker container as "contentor" (pt-PT); BR uses "contêiner" |
| Typing is off: turn on “Type the text on the computer” in this widget's settings | Escrita desativada: ative “Digite o texto no computador” nas definições deste widget | quoted upstream pt label "Digite o texto no computador" kept verbatim though imperative is odd |
| This computer asks to keep the panel pinned. iOS lets only a supervised device pin an app by itself; start Guided Access with a triple-click of the side or Home button (Settings › Accessibility › Guided Access). | Este computador pede para manter o painel fixado. O iOS só deixa um dispositivo supervisionado fixar uma app por si; inicie o Acesso guiado com um triplo clique no botão lateral ou no botão principal (Definições › Acessibilidade › Acesso guiado). | iOS pt-PT names "Acesso guiado", "botão principal", "Bloqueio automático": verify |
| Rome wasn’t built in a day. | Roma e Pavia não se fizeram num dia. | idiom adapted to "Roma e Pavia não se fizeram num dia" |

## pt-BR (9)

| English | Translation | Why |
| --- | --- | --- |
| The addresses could not be saved in the Keychain (%@). | Não foi possível salvar os endereços nas Chaves (%@). | Keychain rendered as "Chaves" (iOS pt-BR name); could be "Keychain" |
| Pinning | Fixação | "Pinning" rendered "Fixação" |
| Hold ended on the computer. Press again to talk. | A transmissão terminou no computador. Aperte de novo para falar. | push-to-talk hold ended rendered as "transmissão" |
| Hold ended. | Transmissão encerrada. | push-to-talk hold ended rendered as "transmissão" |
| resetting | reiniciando | quota "resetting" rendered "reiniciando" |
| power off soon | desliga em breve | charge guard: power will be cut soon; "desliga em breve" |
| , deafened | , ensurdecido | Discord "deafened" as "ensurdecido" |
| The computer did not arm this. | O computador não armou isto. | "arm" power command, literal "armou" |
| This computer asks to keep the panel pinned. iOS lets only a supervised device pin an app by itself; start Guided Access with a triple-click of the side or Home button (Settings › Accessibility › Guided Access). | Este computador pede para manter o painel fixado. O iOS só deixa um dispositivo supervisionado fixar um app sozinho; inicie o Acesso Guiado com um clique triplo no botão lateral ou de Início (Ajustes › Acessibilidade › Acesso Guiado). | iOS Settings path uses "Ajustes" and "botão de Início"; check exact iOS pt-BR names |

## ro (17)

| English | Translation | Why |
| --- | --- | --- |
| Stale | Învechit | 'Învechit' for stale data status; alternative 'Date vechi' |
| Pinning | Fixare | 'Fixare' for Guided Access app pinning row |
| Up | Încărcare | Network upload label; chose 'Încărcare' which can also mean charging |
| The computer did not arm this. | Computerul nu a armat acest lucru. | 'a armat' (power confirm arm step) sounds technical |
| Hold ended on the computer. Press again to talk. | Menținerea s-a încheiat pe computer. Apasă din nou pentru a vorbi. | 'Hold' = push-to-talk lease; 'Menținerea' is a guess |
| Hold ended. | Menținerea s-a încheiat. | same as above |
| Dial | Rotiță | Accessibility label for a rotary dial control; 'Rotiță' |
| The best way out is always through. | Cea mai bună cale de ieșire este întotdeauna prin. | Quote; literal rendering is awkward |
| Ducking on | Atenuare activă | 'Atenuare' for audio ducking |
| , deafened | , fără sunet | Discord 'deafened' rendered as 'fără sunet' (no sound); Discord RO term may differ |
| %@ attachments | %@ atașamente | Romanian plural needs 'de' for 20+ (e.g. '20 de atașamente') |
| %@ new | %@ noi | Gender/plural agreement of 'noi' depends on noun |
| Effort | Efort | AI reasoning effort level; 'Efort' |
| This turn | Această tură | AI conversation turn; 'Această tură' |
| Package power | Putere pachet | CPU package power; 'Putere pachet' |
| Waxing gibbous | Lună gibbous crescătoare | 'gibbous' kept as loanword; Romanian has no common term |
| Waning gibbous | Lună gibbous descrescătoare | same |

## nl (14)

| English | Translation | Why |
| --- | --- | --- |
| Stale | Verouderd | 'Verouderd' for stale data |
| Pinning | Vastzetten | 'Vastzetten' for Guided Access pinning row |
| The computer did not arm this. | De computer heeft dit niet ingeschakeld. | 'ingeschakeld' for arm (power confirm) is approximate |
| Hold ended on the computer. Press again to talk. | Vasthouden is op de computer beëindigd. Druk opnieuw om te praten. | 'Hold' = push-to-talk lease; 'Vasthouden' is a guess |
| Hold ended. | Vasthouden beëindigd. | same as above |
| Sleep | Slaap | Power action button; 'Slaap' vs 'Sluimer' (macOS NL uses 'Sluimer' for sleep) — Hibernate rendered 'Sluimer' may clash |
| Hibernate | Sluimer | 'Sluimer' may be confused with macOS sleep; alternative 'Slaapstand'/'Hibernate' |
| Hold to hibernate | Houd vast voor sluimerstand | see Hibernate |
| Dial | Draaiknop | Accessibility label for a rotary dial; 'Draaiknop' |
| Your earlier save reached the computer. Save again to keep this text. | Je eerdere bewaring heeft de computer bereikt. Bewaar opnieuw om deze tekst te houden. | 'bewaring' is awkward; maybe 'Je eerdere opslag' |
| The best way out is always through. | De beste uitweg is altijd erdoorheen. | Quote; literal rendering |
| , deafened | , hoort niets | Discord 'deafened' rendered 'hoort niets' |
| Effort | Inspanning | AI reasoning effort; 'Inspanning' |
| Stage | Podium | Discord Dutch UI term unsure (Podium) |

## pl (22)

| English | Translation | Why |
| --- | --- | --- |
| Stale | Nieaktualne | 'Nieaktualne' for stale data; gender may need to match a noun |
| Pinning | Przypinanie | 'Przypinanie' for Guided Access pinning row |
| Kept on | Nie wygasa | Rendered 'Nie wygasa' (screen does not sleep) to differ from 'Always on' |
| The computer did not arm this. | Komputer tego nie uzbroił. | 'uzbroił' (arm) is very literal |
| Hold ended on the computer. Press again to talk. | Przytrzymanie zakończyło się na komputerze. Naciśnij ponownie, aby mówić. | 'Hold' = push-to-talk lease; 'Przytrzymanie' is a guess |
| Hold ended. | Przytrzymanie zakończone. | same as above |
| %@ attachments | Załączniki: %@ | Polish plural avoided with 'Załączniki: %@' |
| %1$@ processes, %2$@ apps | Procesy: %1$@, aplikacje: %2$@ | Plural avoided with 'Procesy: …, aplikacje: …' |
| Nothing in the next %@ days. | Nic w ciągu najbliższych dni: %@. | Reworded to avoid plural: 'Nic w ciągu najbliższych dni: %@.' |
| An item holds at most %@ characters. | Pozycja może mieć najwyżej %@ znaków. | '%@ znaków' wrong for 2–4 (znaki) |
| A note holds at most %@ characters. | Notatka może mieć najwyżej %@ znaków. | same plural issue |
| %@ hertz | %@ herców | 'herców' wrong for 2–4 |
| Last copy: %1$@ characters, %2$@ | Ostatnia kopia: znaki: %1$@, %2$@ | Plural avoided with 'znaki: %1$@' |
| %@ is offline | %@ jest offline | Gender of computer names unknown; verbs like 'nie odpowiedział' assume masculine |
| %@ didn't wake up. | %@ się nie wybudził. | masculine past tense assumed |
| Started playing a game | Zaczął grać w grę | masculine 'Zaczął' assumed for a Steam friend |
| , deafened | , ogłuszony | Discord 'deafened' rendered 'ogłuszony'; Discord PL may use 'wyciszone słuchawki' |
| %@ new | Nowe: %@ | Rendered 'Nowe: %@' |
| Checks passed | Testy zaliczone | GitHub checks rendered as 'Testy'; maybe 'Kontrole' |
| The best way out is always through. | Najlepsze wyjście zawsze prowadzi przez środek. | Quote; free rendering |
| Effort | Wysiłek | AI reasoning effort; 'Wysiłek' |
| hot | gorąco jej | 'gorąco jej' assumes feminine pet, matching 'idle' = 'bezczynna' |

## ru (13)

| English | Translation | Why |
| --- | --- | --- |
| “Share copied text with the phone” is off on %@. Turn it on in the agent's Phone bridge settings. | «Делиться скопированным текстом с телефоном» выключено на %@. Включите это в настройках агента «Мост с телефоном». | Agent setting name not in upstream translations; translated freely, may not match the agent's label |
| Turn on Control for the Discord widget on the computer to play sounds. | Включите «Управление» для виджета Discord на компьютере, чтобы проигрывать звуки. | 'Control' option label of the agent's Discord widget not found upstream; guessed |
| Effort | Усилие | Assumed reasoning effort of the AI session |
| Package power | Мощность пакета | CPU package power; wording of 'package' term unsure |
| z | z | Sleep 'z' drawn over pet; kept as is |
| changes | правки | GitHub review state 'changes requested'; shortened |
| The computer did not arm this. | Компьютер не подготовил это. | 'arm' (power action two-step) rendered loosely as 'prepare' |
| Stale | Устарело | Data-staleness status; chosen 'outdated' |
| This turn | Этот ход | AI conversation turn; literal |
| Dial | Регулятор | Accessibility label of the console's rotary dial |
| Rome wasn’t built in a day. | Москва не сразу строилась. | Localized to the equivalent native proverb |
| Didn't catch that | Не расслышал | Masculine first-person past tense used |
| Started playing a game | Начал игру | Masculine past tense for a friend of unknown gender |

## el (16)

| English | Translation | Why |
| --- | --- | --- |
| Stale | Παρωχημένο | Used 'Παρωχημένο' (upstream term for stale); 'Μη ενημερωμένο' may read better |
| power off soon | σύντομα διακοπή ρεύματος | Charge guard context; unclear whether it means the charger/smart plug turns off soon |
| Dial | Περιστροφικό χειριστήριο | Accessibility label for a rotary dial control; translated as 'Περιστροφικό χειριστήριο' |
| Pinning | Καρφίτσωμα | App pinning (Guided Access); 'Καρφίτσωμα' is a literal rendering |
| Ducking on | Ducking ενεργό | Kept 'Ducking' as audio jargon |
| Ducking off | Ducking ανενεργό | Kept 'Ducking' as audio jargon |
| Fixed | Σταθερή | OBS transition duration 'Fixed'; used feminine 'Σταθερή' to agree with διάρκεια |
| The best way out is always through. | Ο καλύτερος τρόπος για να βγεις είναι πάντα να περάσεις μέσα από αυτό. | Quote translation is free; no standard Greek version |
| Deleted code is debugged code. | Ο διαγραμμένος κώδικας είναι κώδικας χωρίς σφάλματα. | Wordplay approximated |
| Drop by drop, a lake is formed. | Σταγόνα σταγόνα γίνεται η λίμνη. | Proverb rendered literally |
| Tap again to allow always · %@ | Πάτα ξανά για «πάντα» · %@ | Shortened to 'Πάτα ξανά για «πάντα»' for space |
| %@ gain | Ενίσχυση %@ | Rendered 'Ενίσχυση %@' (word order swapped) |
| Down | Λήψη | Network download/upload assumed (Λήψη/Αποστολή) |
| Up | Αποστολή | Network download/upload assumed (Λήψη/Αποστολή) |
| Answering at | Απαντά στη διεύθυνση | Label before an address; 'Απαντά στη διεύθυνση' |
| The computer did not arm this. | Ο υπολογιστής δεν το όπλισε. | Power-confirm 'arm' translated as 'όπλισε'; may sound odd |

## vi (20)

| English | Translation | Why |
| --- | --- | --- |
| Stale | Cũ | Status label for old data; used 'Cũ' (upstream uses 'cũ') |
| Pinning | Ghim | Guided Access/app pinning status row; 'Ghim' may be terse |
| up %@ | hoạt động %@ | Uptime fragment; rendered as 'hoạt động %@' |
| Polling every second | Hỏi mỗi giây | 'Hỏi mỗi giây' for HTTP polling; may read oddly |
| Polling every second, stream reconnecting | Hỏi mỗi giây, đang kết nối lại luồng | Same polling wording |
| Ducking on | Giảm âm: bật | Audio ducking; 'Giảm âm' is approximate |
| Ducking off | Giảm âm: tắt | Audio ducking; 'Giảm âm' is approximate |
| changes | cần sửa | GitHub review state 'changes requested'; used 'cần sửa' |
| Full in %@ | Đầy sau %@ | Quota burn forecast; 'Đầy sau %@' may be unclear |
| power off soon | sắp ngắt nguồn sạc | Battery care: charger cut soon; rendered 'sắp ngắt nguồn sạc' |
| The computer did not arm this. | Máy tính không sẵn sàng thực hiện việc này. | Power arm/confirm step; wording approximate |
| Package power | Công suất gói | CPU package power; 'Công suất gói' is literal |
| Dial | Núm xoay | App console rotary dial accessibility label |
| Fixed | Cố định | OBS transition duration not adjustable |
| The best way out is always through. | Cách tốt nhất để thoát ra là luôn đi xuyên qua. | Quote translation, literary |
| Drop by drop, a lake is formed. | Góp gió thành bão. | Used Vietnamese equivalent proverb 'Góp gió thành bão' |
| Tokens | Token | Kept as 'Token' (LLM tokens) |
| APP CONSOLE | BẢNG ĐIỀU KHIỂN ỨNG DỤNG | 'BẢNG ĐIỀU KHIỂN ỨNG DỤNG' is long for a widget header |
| Talking | Đang nói | Push-to-talk state |
| Hold ended. | Đã hết giữ. | Push-to-talk hold lease ended |

## zh-Hans (14)

| English | Translation | Why |
| --- | --- | --- |
| Stale | 数据过时 | Rendered as 数据过时 (data out of date); short status label |
| Ducking on | 闪避已开启 | Audio ducking rendered as 闪避 (Windows zh-Hans term); may be unclear |
| Ducking off | 闪避已关闭 | Audio ducking rendered as 闪避 |
| Effort | 推理强度 | Assumed AI reasoning effort (推理强度) |
| changes | 需更改 | GitHub review state CHANGES_REQUESTED rendered as 需更改 |
| The computer did not arm this. | 电脑未准备此操作。 | "arm" (power command two-step) rendered as 准备 |
| Hold ended on the computer. Press again to talk. | 电脑上的按住已结束。再次按下以说话。 | "Hold" = push-to-talk lease; rendered as 按住 |
| Hold ended. | 按住已结束。 | "Hold" = push-to-talk lease |
| Down | 下行 | Assumed network download/upload rates (下行/上行) |
| Up | 上行 | Assumed network rates |
| The best way out is always through. | 最好的出路永远是穿越。 | Quote translation, literary |
| Deleted code is debugged code. | 删掉的代码就是调试过的代码。 | Quote translation |
| Jeff Sickel | 杰夫·西克尔 | Transliterated name |
| John Johnson | 约翰·约翰逊 | Transliterated name |

## ja (18)

| English | Translation | Why |
| --- | --- | --- |
| Open the PhoneBox agent's settings, turn on **Wi-Fi & Tailscale**, then choose **Pair a phone over Wi-Fi**. It shows a QR code and a check code. | PhoneBox エージェントの設定を開き、**Wi-Fi & Tailscale** をオンにして、**携帯電話をペアリング Wi-Fi** を選びます。QR コードと確認コードが表示されます。 | Button name copied from upstream ja agent label "携帯電話をペアリング Wi-Fi", which is itself awkward; change both if the agent label is fixed |
| Ending processes is off: turn on “Allow ending processes” in a Processes widget on the computer. | プロセスの終了はオフです：コンピュータのプロセスウィジェットで「電話からプロセスを終了するのを許可」をオンにしてください。 | Quoted setting uses upstream agent label 電話からプロセスを終了するのを許可 |
| Stale | データが古い | Rendered as データが古い |
| Ducking on | ダッキング オン | ダッキング may be unfamiliar to non-audio users |
| Effort | 推論レベル | Assumed AI reasoning effort (推論レベル) |
| changes | 変更要求 | GitHub CHANGES_REQUESTED rendered as 変更要求 |
| The computer did not arm this. | コンピュータが準備しませんでした。 | "arm" rendered as 準備 |
| Sleep | スリープ | Power action; スリープ |
| Shut down | シャットダウン | シャットダウン (hold label uses システム終了); consider unifying |
| Hold to shut down | 長押しでシステム終了 | Uses システム終了 vs シャットダウン elsewhere |
| Down | 下り | Assumed network rates (下り/上り) |
| Up | 上り | Assumed network rates |
| Busy | 取り込み中 | Steam status rendered as 取り込み中 |
| The best way out is always through. | 最善の出口は、いつも通り抜けることだ。 | Literary quote translation |
| Drop by drop, a lake is formed. | 塵も積もれば山となる。 | Rendered with the equivalent Japanese proverb 塵も積もれば山となる |
| Measure twice, cut once. | 念には念を入れよ。 | Rendered with Japanese idiom 念には念を入れよ |
| Waxing gibbous | 十三夜月 | traditional moon names (十三夜月/寝待月/有明月) may be less clear than 満ちていく月 etc. |
| Waning gibbous | 寝待月 | see Waxing gibbous |

## ko (19)

| English | Translation | Why |
| --- | --- | --- |
| Pinning | 고정 | Means app pinning (Guided Access / screen pinning); translated as the generic 'pinning' noun. |
| Stale | 오래됨 | Status for old data; chose 'old data' wording. |
| Effort | 노력 | AI reasoning effort level; literal 'effort' may read oddly. |
| Hold ended on the computer. Press again to talk. | 컴퓨터에서 유지가 끝났습니다. 말하려면 다시 누르세요. | Push-to-talk hold/lease; 'hold' rendered as the press-and-hold. |
| Hold ended. | 유지가 끝났습니다. | Push-to-talk hold/lease; 'hold' rendered as the press-and-hold. |
| The computer did not arm this. | 컴퓨터가 이 작업을 준비하지 않았습니다. | 'arm' (power action armed for confirmation) rendered as 'prepare'. |
| Ducking on | 더킹 켜짐 | Audio ducking jargon kept/approximated. |
| Ducking off | 더킹 꺼짐 | Audio ducking jargon kept/approximated. |
| Dial | 다이얼 | Accessibility label for a rotary dial control in the app console. |
| Fixed | 고정 | OBS transition duration shown when the transition has a fixed length. |
| changes | 변경 요청 | GitHub review state CHANGES_REQUESTED, rendered as 'changes requested'. |
| Package power | 패키지 전력 | CPU package power (hardware term). |
| Allow always saves: %@ | 항상 허용 시 저장: %@ | Meaning: choosing Allow Always saves this rule; phrasing unsure. |
| Switches it on the computer’s Home Assistant | 컴퓨터의 Home Assistant에서 전환합니다 | Accessibility hint for toggling an entity; rendered as 'toggles'. |
| Guided Access is on | 사용법 유도 켜짐 | Used iOS Korean term '사용법 유도' for Guided Access. |
| Drop by drop, a lake is formed. | 티끌 모아 태산. | Replaced with the Korean equivalent proverb 티끌 모아 태산. |
| A journey of a thousand miles begins with a single step. | 천 리 길도 한 걸음부터. | Used Korean idiom 천 리 길도 한 걸음부터. |
| , deafened | , 헤드셋 음소거 | Discord 'deafened' rendered as headset mute (헤드셋 음소거). |
| New moon | 삭 | used 삭 (astronomical) rather than 그믐/신월 |

## id (21)

| English | Translation | Why |
| --- | --- | --- |
| Pinning | Penyematan | Means app pinning (Guided Access / screen pinning); translated as the generic 'pinning' noun. |
| Stale | Usang | Status for old data; chose 'old data' wording. |
| Effort | Upaya | AI reasoning effort level; literal 'effort' may read oddly. |
| Hold ended on the computer. Press again to talk. | Penahanan berakhir di komputer. Tekan lagi untuk bicara. | Push-to-talk hold/lease; 'hold' rendered as the press-and-hold. |
| Hold ended. | Penahanan berakhir. | Push-to-talk hold/lease; 'hold' rendered as the press-and-hold. |
| The computer did not arm this. | Komputer tidak menyiapkan ini. | 'arm' (power action armed for confirmation) rendered as 'prepare'. |
| Ducking on | Ducking aktif | Audio ducking jargon kept/approximated. |
| Ducking off | Ducking nonaktif | Audio ducking jargon kept/approximated. |
| Dial | Kenop | Accessibility label for a rotary dial control in the app console. |
| Fixed | Tetap | OBS transition duration shown when the transition has a fixed length. |
| changes | perubahan | GitHub review state CHANGES_REQUESTED, rendered as 'changes requested'. |
| Package power | Daya paket | CPU package power (hardware term). |
| Allow always saves: %@ | Izinkan selalu menyimpan: %@ | Meaning: choosing Allow Always saves this rule; phrasing unsure. |
| Switches it on the computer’s Home Assistant | Mengalihkannya di Home Assistant komputer | Accessibility hint for toggling an entity; rendered as 'toggles'. |
| Pair a Computer | Pasangkan Komputer | Used 'pasangkan' (iOS term) for pair; upstream uses 'Sambungkan'/'Pair' inconsistently. |
| Guided Access is on | Akses Terpandu aktif | Assumed iOS Indonesian term 'Akses Terpandu'. |
| The addresses could not be saved in the Keychain (%@). | Alamat tidak dapat disimpan di Rantai Kunci (%@). | Assumed iOS Indonesian name 'Rantai Kunci' for Keychain. |
| , deafened | , tuli | Discord 'deafened' rendered literally as 'tuli'; may sound odd. |
| Library | Koleksi | Spotify library rendered as 'Koleksi'; Spotify Indonesian may use 'Koleksi Kamu'. |
| %@ d | %@ hr | Days abbreviation 'hr' (hari) chosen; unsure of the usual short form. |
| Drop by drop, a lake is formed. | Sedikit demi sedikit, lama-lama menjadi bukit. | Replaced with Indonesian equivalent proverb (sedikit demi sedikit, lama-lama menjadi bukit). |

## th (22)

| English | Translation | Why |
| --- | --- | --- |
| Pinning | การปักหมุด | Means app pinning (Guided Access / screen pinning); translated as the generic 'pinning' noun. |
| Stale | ข้อมูลเก่า | Status for old data; chose 'old data' wording. |
| Effort | ระดับความพยายาม | AI reasoning effort level; literal 'effort' may read oddly. |
| Hold ended on the computer. Press again to talk. | การกดค้างสิ้นสุดบนคอมพิวเตอร์ กดอีกครั้งเพื่อพูด | Push-to-talk hold/lease; 'hold' rendered as the press-and-hold. |
| Hold ended. | การกดค้างสิ้นสุดแล้ว | Push-to-talk hold/lease; 'hold' rendered as the press-and-hold. |
| The computer did not arm this. | คอมพิวเตอร์ไม่ได้เตรียมสิ่งนี้ | 'arm' (power action armed for confirmation) rendered as 'prepare'. |
| Ducking on | Ducking เปิด | Audio ducking jargon kept/approximated. |
| Ducking off | Ducking ปิด | Audio ducking jargon kept/approximated. |
| Dial | หน้าปัด | Accessibility label for a rotary dial control in the app console. |
| Fixed | คงที่ | OBS transition duration shown when the transition has a fixed length. |
| changes | ขอแก้ไข | GitHub review state CHANGES_REQUESTED, rendered as 'changes requested'. |
| Package power | พลังงานแพ็กเกจ | CPU package power (hardware term). |
| Allow always saves: %@ | อนุญาตเสมอจะบันทึก: %@ | Meaning: choosing Allow Always saves this rule; phrasing unsure. |
| Switches it on the computer’s Home Assistant | สลับใน Home Assistant ของคอมพิวเตอร์ | Accessibility hint for toggling an entity; rendered as 'toggles'. |
| Clipboard Bridge | บริดจ์คลิปบอร์ด | Transliterated 'bridge' (บริดจ์); upstream uses สะพานเชื่อม for Phone bridge. |
| Guided Access is on | การเข้าถึงที่ได้รับการแนะนำเปิดอยู่ | Assumed iOS Thai term การเข้าถึงที่ได้รับการแนะนำ. |
| Follows Auto-Lock | ตามล็อคอัตโนมัติ | Assumed iOS Thai term ล็อคอัตโนมัติ. |
| Dictate | พูดเพื่อพิมพ์ | Rendered as พูดเพื่อพิมพ์; upstream's Dictation translation looked wrong. |
| , deafened | , ปิดหูฟัง | Discord 'deafened' rendered as headset off (ปิดหูฟัง). |
| Didn't catch that | ฟังไม่ทัน | Rendered as 'couldn't hear in time' (ฟังไม่ทัน); maybe 'ฟังไม่ชัด' is better. |
| Drop by drop, a lake is formed. | น้ำทีละหยด รวมกันเป็นทะเลสาบ | Literal translation of the Turkish proverb. |
| %@ new | ใหม่ %@ | Word order 'ใหม่ %@' chosen for tight space. |

## uk (16)

| English | Translation | Why |
| --- | --- | --- |
| “Share copied text with the phone” is off on %@. Turn it on in the agent's Phone bridge settings. | «Ділитися скопійованим текстом з телефоном» вимкнено на %@. Увімкніть це в налаштуваннях агента «Міст із телефоном». | Agent setting name not in upstream translations; translated freely, may not match the agent's label |
| Turn on Control for the Discord widget on the computer to play sounds. | Увімкніть «Керування» для віджета Discord на комп’ютері, щоб відтворювати звуки. | 'Control' option label of the agent's Discord widget not found upstream; guessed |
| Effort | Зусилля | Assumed reasoning effort of the AI session |
| Package power | Потужність пакета | CPU package power; wording of 'package' term unsure |
| z | z | Sleep 'z' drawn over pet; kept as is |
| changes | правки | GitHub review state 'changes requested'; shortened |
| The computer did not arm this. | Комп’ютер не підготував це. | 'arm' (power action two-step) rendered loosely as 'prepare' |
| Stale | Застаріло | Data-staleness status; chosen 'outdated' |
| This turn | Цей хід | AI conversation turn; literal |
| Dial | Регулятор | Accessibility label of the console's rotary dial |
| Rome wasn’t built in a day. | Не відразу Київ будувався. | Localized to the equivalent native proverb |
| Typing is off: turn on “Type the text on the computer” in this widget's settings | Введення вимкнено: увімкніть «Друкувати текст на комп’ютері» в налаштуваннях цього віджета | Upstream uk label is imperative ('Введіть текст…'); used 'Друкувати текст на комп’ютері' instead |
| Turn on “Send keys to the computer” in this widget's settings | Увімкніть «Надсилати клавіші на комп’ютер» у налаштуваннях цього віджета | Upstream uk label mistranslates 'keys' as 'ключі'; used 'клавіші' |
| Waiting for the computer's shortcuts. | Очікування ярликів комп’ютера. | Used 'ярлик' for shortcut; upstream uk mixes 'ярлик' and 'скорочення' |
| Didn't catch that | Не розчув | Masculine first-person past tense used |
| Started playing a game | Почав гру | Masculine past tense for a friend of unknown gender |

## hi (15)

| English | Translation | Why |
| --- | --- | --- |
| Stale | पुराना डेटा | Rendered as 'पुराना डेटा' (old data) for the connection status; no exact short Hindi term. |
| Pinning | पिन करना | Guided Access pinning; translated literally as 'पिन करना'. |
| Guided Access is on | निर्देशित ऐक्सेस चालू है | Used 'निर्देशित ऐक्सेस' for Apple's Guided Access; not verified against current Apple Hindi strings. |
| Open the PhoneBox agent's settings, turn on **Wi-Fi & Tailscale**, then choose **Pair a phone over Wi-Fi**. It shows a QR code and a check code. | PhoneBox एजेंट की सेटिंग्ज़ खोलें, **Wi-Fi & Tailscale** चालू करें, फिर **Wi-Fi पर एक फोन जोड़ें** चुनें। यह एक QR कोड और एक जाँच कोड दिखाता है। | Bold button label copied from the upstream Hindi agent string ('Wi-Fi पर एक फोन जोड़ें'). |
| Show | दिखाएँ | Picker label in the Discord widget (which tab to show); 'दिखाएँ' may read oddly as a picker title. |
| Dial | डायल | Accessibility label for a rotary dial control; transliterated 'डायल'. |
| Fixed | निश्चित | OBS transition duration that cannot be changed; 'निश्चित' assumed. |
| Ducking on | डकिंग चालू | Audio ducking; kept the English loanword 'डकिंग'. |
| Effort | प्रयास | AI session reasoning effort; 'प्रयास' is literal. |
| The best way out is always through. | बाहर निकलने का सबसे अच्छा रास्ता हमेशा उससे होकर गुज़रना है। | Quote translation; idiomatic meaning may be weaker. |
| Deleted code is debugged code. | मिटाया गया कोड डिबग किया गया कोड है। | Quote translation, literal. |
| Drop by drop, a lake is formed. | बूँद-बूँद से सागर भरता है। | Used the common Hindi proverb wording ('सागर' instead of lake). |
| %@ h | %@ घं॰ | Abbreviated hours as 'घं॰'; check fit. |
| First quarter | शुक्ल अष्टमी | rendered as शुक्ल अष्टमी (lunar-calendar term) |
| Last quarter | कृष्ण अष्टमी | rendered as कृष्ण अष्टमी |

## cs (16)

| English | Translation | Why |
| --- | --- | --- |
| “Share copied text with the phone” is off on %@. Turn it on in the agent's Phone bridge settings. | „Sdílet zkopírovaný text s telefonem“ je na %@ vypnuté. Zapněte to v nastavení agenta Most k telefonu. | Agent setting name not in upstream translations; translated freely, may not match the agent's label |
| Turn on Control for the Discord widget on the computer to play sounds. | Zapněte Ovládání pro widget Discord na počítači, abyste mohli přehrávat zvuky. | 'Control' option label of the agent's Discord widget not found upstream; guessed |
| Effort | Úsilí | Assumed reasoning effort of the AI session |
| Package power | Příkon pouzdra | CPU package power; wording of 'package' term unsure |
| z | z | Sleep 'z' drawn over pet; kept as is |
| changes | změny | GitHub review state 'changes requested'; shortened |
| The computer did not arm this. | Počítač to nepřipravil. | 'arm' (power action two-step) rendered loosely as 'prepare' |
| Stale | Zastaralé | Data-staleness status; chosen 'outdated' |
| This turn | Tento tah | AI conversation turn; literal |
| Dial | Otočný ovladač | Accessibility label of the console's rotary dial |
| Rome wasn’t built in a day. | Řím nebyl postaven za den. | Localized to the equivalent native proverb |
| Up | Odesílání | Network upload label; used 'Odesílání' |
| Didn't catch that | Nerozuměl jsem | Masculine first-person past tense used |
| %@ is no longer installed. | %@ už není nainstalováno. | Neuter agreement assumed for game name |
| Focus %1$@/%2$@ | Soustředění %1$@/%2$@ | Pomodoro focus round; 'Soustředění' may be long |
| Started playing a game | Začal hrát hru | Masculine past tense for a friend of unknown gender |

## ar (17)

| English | Translation | Why |
| --- | --- | --- |
| Stale | بيانات قديمة | Rendered as 'بيانات قديمة' (old data) for the connection status. |
| Pinning | التثبيت | Guided Access pinning; translated as 'التثبيت', which can also mean 'installation'. |
| Open the PhoneBox agent's settings, turn on **Wi-Fi & Tailscale**, then choose **Pair a phone over Wi-Fi**. It shows a QR code and a check code. | افتح إعدادات وكيل PhoneBox، وشغّل **Wi-Fi & Tailscale**، ثم اختر **زوج هاتف عبر Wi-Fi**. يعرض رمز QR ورمز تحقق. | Bold button label copied from the upstream Arabic agent string ('زوج هاتف عبر Wi-Fi'), which differs from this app's term 'إقران'. |
| Typing is off: turn on “Type the text on the computer” in this widget's settings | الكتابة متوقفة: شغّل “اكتب النص على الحاسوب” في إعدادات هذه الأداة | Quoted option uses the upstream Arabic label with 'الحاسوب' while the rest of the app uses 'الكمبيوتر'. |
| Turn on “Send keys to the computer” in this widget's settings | شغّل “إرسال المفاتيح إلى الحاسوب” في إعدادات هذه الأداة | Quoted option uses the upstream Arabic label with 'الحاسوب'. |
| Dial | القرص الدوّار | Accessibility label for a rotary dial control; 'القرص الدوّار' assumed. |
| Down | تنزيل | Network download/upload speed labels assumed ('تنزيل'/'رفع'). |
| Swap %1$@ of %2$@ | التبديل %1$@ من %2$@ | Swap memory rendered as 'التبديل'; might be better as 'ذاكرة التبديل' if space allows. |
| %@ gain | كسب %@ | Audio gain as 'كسب'; jargon. |
| Ducking on | الخفض التلقائي قيد التشغيل | Audio ducking rendered as 'الخفض التلقائي'. |
| , deafened | ، الصوت مكتوم عنه | Discord 'deafened' rendered as 'الصوت مكتوم عنه'; unsure of Discord's Arabic term. |
| %@ d | %@ ي | Day abbreviation 'ي' is unusual in Arabic UI. |
| %@ min ago | قبل %@ د | Minute abbreviation 'د' and hour 'س' may be too terse. |
| 1 attachment | مرفق واحد | Plural forms not handled; '%@ مرفقات' is grammatically right only for 3–10. |
| %1$@, %2$@ channels | %1$@، %2$@ قناة | Arabic plural agreement with numbers not handled (used singular 'قناة'). |
| Fixed | ثابتة | OBS transition duration that cannot be changed; 'ثابتة' assumed. |
| The best way out is always through. | أفضل طريق للخروج هو دائمًا العبور. | Quote translation; meaning may be weaker. |

## zh-Hant (11)

| English | Translation | Why |
| --- | --- | --- |
| Stale | 資料過時 | Rendered as 資料過時 |
| Ducking on | 閃避已開啟 | Audio ducking rendered as 閃避 |
| Ducking off | 閃避已關閉 | Audio ducking rendered as 閃避 |
| Effort | 推理強度 | Assumed AI reasoning effort (推理強度) |
| changes | 需修改 | GitHub CHANGES_REQUESTED rendered as 需修改 |
| The computer did not arm this. | 電腦未準備此操作。 | "arm" rendered as 準備 |
| Down | 下載 | Assumed network download/upload (下載/上傳) |
| Up | 上傳 | Assumed network rates |
| Ending processes is off: turn on “Allow ending processes” in a Processes widget on the computer. | 結束程序已關閉：請在電腦上的「程序」小工具中開啟「允許從手機終止程式」。 | Quoted setting uses upstream agent label 允許從手機終止程式 (程式) while the rest uses 程序 |
| Jeff Sickel | 傑夫·西克爾 | Transliterated name |
| John Johnson | 約翰·約翰遜 | Transliterated name |
