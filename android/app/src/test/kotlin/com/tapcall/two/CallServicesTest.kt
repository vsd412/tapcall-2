package com.tapcall.two

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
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
}
