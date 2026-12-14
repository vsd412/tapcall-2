package com.tapcall

import org.junit.Assert.*
import org.junit.Test

class CameraVideoTest {
    private val session = "a".repeat(32)
    private val tag = "TC1 $session "
    private val id = "$session-1"
    private val number = "10000000000"
    private val file = CameraEvent.File(id, "00001-fall.mp4", 16, 20123)
    private val video = ByteArray(16).apply { "ftyp".toByteArray().copyInto(this, 4) }

    @Test fun sessionBindingAndSplitFrames() {
        val f = CameraFrames(session, false, false)
        assertTrue(f.feed("${tag}EVENT 1 fall\n${tag}REA").isEmpty())
        assertEquals(listOf(CameraEvent.Ready), f.feed("DY\r\n"))
        assertTrue(f.feed("TC1 old EVENT 1 fall\n${tag}EVENT 1 test\n${tag}EVENT 1 suspect\n").isEmpty())
        assertEquals(listOf(CameraEvent.Signal(id,"fall")), f.feed("${tag}EVENT 1 fall\n${tag}EVENT 1 fall\n"))
        for (name in listOf("../00001-fall.mp4", "00001-suspect.mp4", "00001-test.mp4")) {
            assertTrue(f.feed("${tag}CLIP 1 $name 16 20123\n").isEmpty())
        }
        val clip = "${tag}CLIP 1 00001-fall.mp4 16 20123\n"
        assertEquals(listOf(file, CameraEvent.End), f.feed(clip + clip + "${tag}END\n${tag}EVENT 2 fall\n"))
    }

    @Test fun upgradeUsesOneEventAndTrialRejectsLiveSignals() {
        val f = CameraFrames(session,false,true)
        assertEquals(listOf(CameraEvent.Ready,CameraEvent.Signal(id,"suspect"),
            CameraEvent.Signal(id,"fall"),CameraEvent.Missing(id)),
            f.feed("${tag}READY\n${tag}EVENT 1 suspect\n${tag}EVENT 1 fall\n${tag}CLIP 1 00001-fall.mp4 99000000 5000\n"))
        val demo = CameraFrames(session,true,true)
        assertEquals(listOf(CameraEvent.Ready,CameraEvent.Signal(id,"test")),
            demo.feed("${tag}READY\n${tag}EVENT 1 suspect\n${tag}EVENT 1 fall\n${tag}EVENT 1 test\n"))
    }

    @Test fun noReleaseOnCancelExpiredChangedRecipientOrTest() {
        for ((who,send,kind,now) in listOf(
            listOf(number,false,"fall",1L), listOf("20000000000",true,"fall",1L),
            listOf(number,true,"test",1L),listOf(number,true,"fall",90001L))) {
            val gate = ClipApproval(id,number,kind as String,0)
            gate.attach(file.copy(name="00001-$kind.mp4"),video)
            gate.allow(who as String,send as Boolean)
            assertNull(gate.take(now as Long))
            gate.allow(number,true)
            assertNull(gate.take(now))
        }
    }

    @Test fun approvedVideoOnlyOnceInEitherOrder() {
        for (early in listOf(false,true)) {
            val gate = ClipApproval(id,number,"fall",0)
            gate.attach(file.copy(id="older"),video)
            if (early) gate.allow(number,true) else gate.attach(file,video)
            assertNull(gate.take(1000))
            if (early) gate.attach(file,video) else gate.allow(number,true)
            assertArrayEquals(video, gate.take(2000)!!.bytes)
            assertNull(gate.take(2001))
        }
    }

    @Test fun pduHasOneRecipientUtf8TextAndExactBinaryPart() {
        val clip = video + ByteArray(216721) { (it % 251).toByte() }
        val message = "偵測到跌倒，請聯絡我確認平安。"
        val data = FallMmsPdu.encode(number,message,clip,21024,"T1")
        assertEquals(0x8c, data[0].toInt() and 255)
        assertEquals(0x80, data[1].toInt() and 255)
        assertTrue(data.size <= 307200)
        val header = data.copyOfRange(0,data.size-clip.size).toString(Charsets.UTF_8)
        assertTrue(header.contains("+$number/TYPE=PLMN"))
        assertTrue(header.contains("video/mp4"))
        assertTrue(header.contains("21024ms"))
        assertTrue(header.contains(message))
        assertArrayEquals(clip,data.copyOfRange(data.size-clip.size,data.size))
        assertThrows(IllegalArgumentException::class.java) {
            FallMmsPdu.encode("10000000000,10000000001",message,clip,1000,"a")
        }
        assertThrows(IllegalArgumentException::class.java) {
            FallMmsPdu.encode(number,message,ByteArray(123),1000,"a")
        }
    }
}
