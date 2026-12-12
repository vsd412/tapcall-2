package com.tapcall.two

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.assertFalse
import org.junit.Test

class CallServicesTest {
    private val target = "com.whatsapp"
    private val business = "com.whatsapp.w4b"
    private val pending = PendingConfirm(target, "85255431758", setOf("Mom"), 4500)
    private fun button(label: String) = DialogButton(listOf(label), true, true, true)
    private val cancel = button("Cancel")
    private val video = button("Video call")

    private fun match(
        title: String = "Call Mom?", message: String = "Start video call?",
        confirm: String = "Video call", negative: String = "Cancel",
        request: PendingConfirm = pending, owner: String = request.target,
        buttons: List<DialogButton> = listOf(button(negative), button(confirm)),
        input: Boolean = false, hangup: Boolean = false
    ) = videoConfirmIndex(request, owner, listOf(title, message), buttons, input, hangup)

    private val chat = pending.copy(fromChatFallback = true)

    @Test fun recipientFreePromptsRequireVerifiedChatTap() {
        for ((prompt, negative, confirm) in listOf(
            Triple("开始视频通话吗？", "取消", "通话"),
            Triple("開始視像通話嗎？", "取消", "通話"),
            Triple("開始視訊通話嗎？", "取消", "通話"),
            Triple("Start video call?", "Cancel", "Call")
        )) {
            assertEquals(1, match("", prompt, confirm, negative, chat))
            assertNull(match("", prompt, confirm, negative, pending))
        }
        assertNull(match("Mom", "开始视频通话吗？", "通话", "取消", pending))
        assertNull(match("", confirm = "Video call"))
        assertEquals(1, match("", confirm = "Video call", request = chat.copy(target = business)))
        assertEquals(1, match("", "发起视频通话吗？", "视频通话", "取消", chat))
    }

    @Test fun chatRequiresExplicitVideoPromptAndNoConflictingNumber() {
        assertNull(match("", "开始语音通话吗？", "通话", "取消", chat))
        assertNull(match("", "Start voice call?", "Call", "Cancel", chat))
        assertNull(match("", "Start voice call?", "通话", "取消", chat))
        assertNull(match("", "Start video?", request = chat))
        assertNull(match("Mom +852 9999 0000", confirm = "Call", request = chat))
        assertNull(match("+85255431758 or +85299990000", request = chat))
        assertEquals(1, match("+852 5543 1758", confirm = "Call", request = chat))
    }

    @Test fun chatRequiresSafeWindowAndOneAllowedAction() {
        for (label in listOf("呼叫", "拨打", "继续", "Video")) {
            assertNull(match("", confirm = label, request = chat))
        }
        val call = button("Call")
        assertNull(match("", request = chat, buttons = listOf(call)))
        assertNull(match("", request = chat, buttons = listOf(cancel, call, video)))
        assertNull(match("", request = chat, buttons = listOf(cancel, call.copy(enabled = false))))
        assertNull(match("", request = chat, input = true))
        assertNull(match("", request = chat, hangup = true))
        assertNull(match("", request = chat, owner = business))
    }

    @Test fun simplifiedNumberAndSavedName() {
        for (label in listOf("视频通话", "开始视频通话", "发起视频通话", "视频")) {
            assertEquals(1, match("要向+852 5543 1758发起通话吗？", "开始视频通话吗？", label, "取消",
                pending.copy(names = emptySet())))
            assertEquals(1, match("要向 Testb 发起通话吗？", "开始视频通话吗？", label, "取消",
                pending.copy(names = setOf("Other", " testB "))))
        }
    }

    @Test fun shortNamesRequireWholeAsciiTokens() {
        val r = pending.copy(names = setOf("R"))
        assertEquals(1, match("要向 R 发起通话吗？", "开始视频通话吗？", "视频通话", "取消", r))
        assertEquals(1, match("Call r?", request = r))
        assertNull(match(request = r))
        assertNull(match(request = pending.copy(names = setOf("Start", "Video", "Call"))))
        assertNull(match("Call R2?", request = r))
        assertNull(match(request = pending.copy(names = setOf("mo", " ", "ar"))))
    }

    @Test fun hongKongAndTaiwan() {
        for (label in listOf("視像通話", "開始視像通話", "發起視像通話", "視像")) {
            assertEquals(1, match("要撥打給 +852 5543 1758 嗎？", "開始視像通話嗎？", label, "取消"))
        }
        for (label in listOf("視訊通話", "開始視訊通話", "發起視訊通話", "視訊")) {
            assertEquals(1, match("要通話給 媽媽 嗎？", "開始視訊通話嗎？", label, "取消",
                pending.copy(names = setOf("媽媽"))))
        }
    }

    @Test fun englishAndBusiness() {
        for (label in listOf("Video call", "Call", "Video", "START VIDEO CALL")) {
            assertEquals(1, match("Call +852 5543 1758?", confirm = label))
            assertEquals(1, match(confirm = label, request = pending.copy(target = business)))
        }
        assertEquals(1, match(message = "Start video?"))
        assertNull(match(message = "Start video?", confirm = "Call"))
        assertEquals(1, match(buttons = listOf(cancel, video.copy(labels = listOf("", "Video")))))
    }

    @Test fun wrongRecipientOrPartialNumber() {
        for (title in listOf("Call +852 9999 0000?", "Call Other Person?", "Call 5543 1758?",
            "Call +852 5543 17589?", "Call Mommy?", "Call +85255431758 or +85299990000?")) {
            assertNull(title, match(title))
        }
    }

    @Test fun voiceOnlyAndUnrelatedDialogs() {
        assertNull(match("要向 Mom 发起通话吗？", "开始语音通话吗？", "语音通话", "取消"))
        assertNull(match(message = "Start voice call?"))
        assertNull(match("Mom", "Change settings?"))
        assertNull(match(confirm = "Allow"))
        assertNull(match(negative = "Later"))
    }

    @Test fun rejectChatActiveCallAndOtherPackages() {
        assertNull(match(buttons = listOf(video)))
        assertNull(match(input = true))
        assertNull(match(hangup = true))
        assertNull(match(owner = business))
        assertNull(match(request = pending.copy(target = "another.app")))
    }

    @Test fun requireDistinctVisibleCancelAndOneActionableConfirm() {
        assertNull(match(buttons = listOf(cancel.copy(visible = false), video)))
        assertNull(match(buttons = listOf(video.copy(labels = listOf("Cancel", "Video")))))
        assertNull(match(buttons = listOf(cancel, video, button("Call"))))
        for (bad in listOf(video.copy(enabled = false), video.copy(visible = false),
            video.copy(clickable = false))) {
            assertNull(match(buttons = listOf(cancel, bad)))
            assertEquals(2, match(buttons = listOf(cancel, bad, video)))
        }
    }

    private val shade = "com.android.systemui"
    private val yes = BoardNode("TextView", text = "接听")
    private val no = BoardNode("ImageView", description = "拒绝")

    @Test fun localizedNotificationTitles() {
        for (title in listOf("接听视频通话", "接听语音通话", "接聽視像通話", "接聽視訊通話",
            "接聽語音通話", "视频", "視像", "視訊", " Video ", "ACCEPT", "接听通话", "接聽通話",
            "\u200eAnswer   call", "Tap to answer", "WhatsApp 接听视频通话")) {
            assertEquals(title, boardAnswer, notificationControl(title))
        }
        for (title in listOf("拒接", "拒绝", "拒絕", "挂断", "掛斷", "拒绝接听", "拒絕接聽",
            "忽略", "拒絕來電", "拒绝来电", "点击拒绝接听", "Decline", "Reject call")) {
            assertEquals(title, boardDecline, notificationControl(title))
        }
        for (title in listOf("Unanswered", "Video settings", "Start video call", "结束录制",
            "Accept or decline", "拒绝 / 接听", "", "Mute")) assertNull(title, notificationControl(title))
    }

    @Test fun hyperOsRequiresDistinctVisibleActionsWithinOneSystemUiWindow() {
        for ((accept, reject) in listOf("接听" to "拒绝", "視像" to "拒絕", "視訊" to "掛斷", "Video" to "Decline")) {
            assertTrue(incomingBanner(shade, listOf(yes.copy(text = accept), no.copy(description = reject))))
        }
        assertTrue(incomingBanner(shade, listOf(BoardNode("Button", text = "Answer"),
            BoardNode("ImageButton", description = "Decline"))))
        assertFalse(incomingBanner(target, listOf(yes, no)))
        assertFalse(incomingBanner(shade, listOf(yes)))
        assertFalse(incomingBanner(shade, listOf(no)))
        assertFalse(incomingBanner(shade, listOf(yes, no.copy(visible = false))))
        assertFalse(incomingBanner(shade, listOf(yes.copy(kind = "ViewGroup"), no)))
        assertFalse(incomingBanner(shade, listOf(yes.copy(description = "拒绝"))))
        assertFalse(incomingBanner(shade, listOf(BoardNode("ImageView", id = "answer_btn"), no)))
    }

    @Test fun clientImagesAndButtonsCanDelegateClicksButMessagesCannot() {
        val image = BoardNode("ImageView", description = "接聽語音通話")
        val pair = listOf(image, no)
        assertEquals(0, clientActionIndex(pair, true, true, false, false))
        assertEquals(1, clientActionIndex(pair, false, false, false, false))
        assertFalse(boardAnswer.matches(yes))
        assertTrue(boardAnswer.matches(yes.copy(clickable = true)))
        assertTrue(boardAnswer.matches(image.copy(kind = "ImageButton")))
        assertFalse(boardAnswer.matches(image.copy(visible = false)))
        assertFalse(boardHangup.matches(BoardNode("TextView", text = "end call")))
        for (input in listOf(BoardNode("View", editable = true), BoardNode("View", id = "entry"),
            BoardNode("View", id = "conversation_entry", visible = false))) {
            for (accept in listOf(true, false))
                assertNull(clientActionIndex(pair + input, accept, true, true, true))
        }
    }

    @Test fun activeWindowAndCallContextLimitGenericLabels() {
        val end = listOf(BoardNode("Button", text = "結束"))
        assertNull(clientActionIndex(end, false, false, false, true))
        assertNull(clientActionIndex(end, false, true, false, false))
        assertEquals(0, clientActionIndex(end, false, true, false, true))
        val video = listOf(BoardNode("Button", text = "Video"))
        assertNull(clientActionIndex(video, true, true, false, false))
        assertNull(clientActionIndex(video, true, true, false, true))
        assertEquals(0, clientActionIndex(video + no, true, true, false, false))
        val hangup = no.copy(description = "挂断")
        assertNull(clientActionIndex(video + hangup, true, true, false, true))
        assertEquals(1, clientActionIndex(video + hangup, false, true, false, true))
        val answer = BoardNode("ImageView", id = "answer_btn")
        assertEquals(1, clientActionIndex(video + answer + no, true, true, true, false))
        for (id in listOf("answer_call_btn", "voip_call_answer_btn", "answer_btn"))
            assertTrue(boardAnswer.matches(BoardNode("View", id = id)))
        for (id in listOf("end_call_btn", "end_call_button", "end_call", "voip_call_end_btn",
            "call_end_btn", "decline_call_btn")) assertTrue(boardHangup.matches(BoardNode("View", id = id)))
    }

    @Test fun ongoingActionRequiresUniqueOwnedHangupWithoutAnswer() {
        for (title in listOf("结束视频通话", "結束視像通話", "結束視訊通話", "挂断通话", "掛斷通話",
            "结束", "結束", "挂断", "掛斷", "Hang Up", " END   CALL ", "Leave call")) {
            assertEquals(title, 1, ongoingActionIndex(business, listOf("Mute", title), listOf(target, business)))
        }
        assertNull(ongoingActionIndex(target, emptyList(), emptyList()))
        assertNull(ongoingActionIndex(target, listOf("挂断"), listOf(business)))
        assertNull(ongoingActionIndex(target, listOf("End call"), listOf(null)))
        assertNull(ongoingActionIndex("other", listOf("Hang up"), listOf("other")))
        for (titles in listOf(listOf("视频", "挂断"), listOf("End call", "Hang up"), listOf("Mute", "Decline")))
            assertNull(ongoingActionIndex(target, titles, listOf(target, target)))
    }

    @Test fun unrelatedUpdatesPreserveRingingAndVerifiedTransitionDisarmsAnswer() {
        val calls = BoardCalls<String, String>()
        calls.ring(target, "pair", 100)
        assertFalse(calls.ongoing(target, null, null, 200))
        assertFalse(calls.ongoing(target, business, "foreign", 300))
        assertFalse(calls.ongoing(business, business, "other", 400))
        assertEquals("pair", calls.incoming)
        assertTrue(calls.ongoing(target, target, "end", 500))
        assertNull(calls.incoming)
        assertEquals("end", calls.ongoingHangup)
        calls.ring(business, "new", 600)
        assertNull(calls.ongoingHangup)
        calls.expire(60_599)
        assertEquals("new", calls.incoming)
        calls.expire(60_600)
        assertNull(calls.incoming)
        calls.ongoing(target, target, "end", 70_000)
        calls.expire(70_000 + 43_200_000)
        assertNull(calls.ongoingHangup)
        calls.ring(target, "pair", 50_000_000)
        calls.clear()
        assertNull(calls.incoming)
    }

    @Test fun hyperOsBannerMatchesVideoCallButton() {
        for (host in listOf("com.android.systemui", "com.miui.notification")) {
            for ((yesLabel, noLabel) in listOf(
                "视频通话" to "拒接",
                "視像通話" to "拒接",
                "視訊通話" to "拒絕",
                "Video call" to "Decline"
            )) {
                assertEquals(boardAnswer, notificationControl(yesLabel))
                assertEquals(boardDecline, notificationControl(noLabel))
                assertTrue(incomingBanner(host, listOf(
                    BoardNode("TextView", text = noLabel),
                    BoardNode("TextView", text = yesLabel)
                )))
            }
        }
    }

    private val pickup = ActionToken("pick", target)
    private val decline = ActionToken("reject", target)
    private val summaryActions = listOf(NamedAction("拒接", decline), NamedAction("视频通话", pickup))

    @Test fun emptySummaryAndPartialVersionsCannotMaskOrCombineWithChild() {
        val summary = CallSnapshot<String>(target, emptyList())
        val partials = summaryActions.map { CallSnapshot(target, listOf(it)) }
        val foreign = CallSnapshot(target, emptyList(), pickup, ActionToken("reject", business))
        val invalid = listOf(summary, foreign) + partials
        assertNull(invalid.incomingCall())
        val child = CallSnapshot(target, summaryActions)
        val other = CallSnapshot(target, emptyList(), pickup, decline)
        assertEquals(child, (invalid + child + other).incomingCall())
        assertEquals(other, (invalid + other + child).incomingCall())
    }

    @Test fun liveHangupRequiresOwnedActionAndNoRingingPair() {
        val end = ActionToken("end", business)
        val foreign = CallSnapshot(target, emptyList(), hang = end)
        val ongoing = CallSnapshot(business, listOf(NamedAction("掛斷", end)))
        assertNull(listOf(foreign).ongoingHangup())
        assertEquals("end", listOf(foreign, ongoing).ongoingHangup())
        assertNull(listOf(ongoing, CallSnapshot(target, summaryActions)).ongoingHangup())
    }

    @Test fun enabledListenerMatchesOnlyWholeFullOrShortComponents() {
        val full = "com.tapcall.two/com.tapcall.two.CallNotificationService"
        val short = "com.tapcall.two/.CallNotificationService"
        for (entry in listOf(full, short)) {
            assertEquals(entry, enabledListenerEntry("bad:other/.Listener:$entry:", full, short))
            assertNull(enabledListenerEntry("x$entry:${entry}Extra", full, short))
        }
        assertNull(enabledListenerEntry(null, full, short))
        assertNull(enabledListenerEntry("com.tapcall.two/.Other:other/.CallNotificationService", full, short))
    }

    @Test fun callStyleExtrasAndTwoActionGroupSummaryResolveIndependently() {
        val expected = "pick" to "reject"
        assertEquals(expected, CallSnapshot(target, summaryActions).pair)
        assertEquals(expected, CallSnapshot(target, emptyList(), pickup, decline,
            type = android.app.Notification.CallStyle.CALL_TYPE_INCOMING).pair)
        assertEquals(expected, CallSnapshot(target, summaryActions.take(1), answer = pickup).pair)
        assertNull(CallSnapshot(target, summaryActions.take(1)).pair)
        assertNull(CallSnapshot(target, summaryActions.drop(1)).pair)
        assertNull(CallSnapshot(target, emptyList(), pickup, pickup).pair)
        assertNull(CallSnapshot(target, summaryActions,
            type = android.app.Notification.CallStyle.CALL_TYPE_ONGOING).pair)
    }

    @Test fun duplicateActionsRequireOneDistinctOwnedIntentOrAuthoritativeExtra() {
        val duplicate = NamedAction("Answer", pickup)
        val foreign = NamedAction("Answer", ActionToken("foreign", business))
        val other = NamedAction("Answer", ActionToken("other", target))
        assertEquals("pick" to "reject", CallSnapshot(target, summaryActions + duplicate + foreign).pair)
        assertNull(CallSnapshot(target, summaryActions + other).pair)
        assertEquals("pick" to "reject", CallSnapshot(target, summaryActions + other, pickup).pair)
        assertNull(CallSnapshot(target, listOf(foreign), decline = decline).pair)
        assertNull(CallSnapshot(target, emptyList(), pickup, ActionToken("reject", null)).pair)
        assertNull(CallSnapshot(business, summaryActions).pair)
    }

    @Test fun partialUpdateCannotDisarmRingingButExplicitOngoingCan() {
        val end = ActionToken("end", target)
        val actions = listOf(NamedAction("挂断", end))
        assertNull(CallSnapshot(target, actions).ongoing(true))
        assertNull(CallSnapshot(target, actions, decline = decline).ongoing(false))
        assertNull(CallSnapshot(target, actions, type = android.app.Notification.CallStyle.CALL_TYPE_INCOMING)
            .ongoing(false))
        assertEquals(end, CallSnapshot(target, actions, type = android.app.Notification.CallStyle.CALL_TYPE_ONGOING)
            .ongoing(true))
        assertEquals(end, CallSnapshot(target, emptyList(), hang = end).ongoing(true))
        assertNull(CallSnapshot(target, emptyList(), hang = ActionToken("end", business)).ongoing(true))
    }

    @Test fun invisibleShadeWrapperDoesNotHideVisibleChildren() {
        val wrapper = BoardNode("ViewGroup", visible = false)
        val tree = listOf(BoardNode("ViewGroup"), wrapper, yes, no)
        val walk = breadthFirst(0, 2000) {
            when (it) {
                0 -> sequenceOf(1)
                1 -> sequenceOf(2, 3)
                else -> emptySequence()
            }
        }
        assertEquals(BannerMatch.WALK, bannerSearch("com.miui.systemui", true, boardAnswer, boardDecline,
            emptySequence(), walk) { tree[it] })
        assertEquals(BannerMatch.ANSWER_ONLY, bannerSearch(shade, true, boardAnswer, boardDecline,
            emptySequence(), walk) { if (it == 3) no.copy(visible = false) else tree[it] })
    }

    @Test fun frameworkResultsCanReachPastShadeBudgetAndStopBeforeWalk() {
        val walk = breadthFirst(0, 2000) { if (it == 0) (1..3000).asSequence() else emptySequence() }
        assertEquals(1999, walk.last())
        val results = sequenceOf(2500, 2500, 2501)
        assertEquals(BannerMatch.INDEXED, bannerSearch(null, true, boardAnswer, boardDecline, results,
            sequence<Int> { error("unexpected walk") }) {
            if (it == 2500) yes.copy(text = "视频通话") else no.copy(description = "拒接")
        })
        assertFalse(incomingBanner(null, listOf(yes, no)))
        assertFalse(incomingBanner("other", listOf(yes, no), systemWindow = true))
        assertEquals(BannerMatch.ANSWER_ONLY, bannerSearch(shade, true, boardAnswer, boardDecline,
            sequenceOf(1, 1), sequenceOf(1)) { yes.copy(description = "拒接") })
    }

    @Suppress("DEPRECATION")
    @Test fun launchPrivilegesAreForVerifiedAnswersOnly() {
        for (sdk in listOf(24, 33, 34, 35, 36)) assertNull(answerLaunchMode(sdk, false))
        for (sdk in listOf(24, 33)) assertNull(answerLaunchMode(sdk, true))
        for (sdk in listOf(34, 35)) assertEquals(android.app.ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED,
            answerLaunchMode(sdk, true))
        assertEquals(android.app.ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOW_IF_VISIBLE,
            answerLaunchMode(36, true))
    }
}
