package com.parsdiag.obd;

import org.junit.Test;

import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;

/**
 * Protocol level tests for the ELM327 response parsers.
 * Covers both spaced answers (ATS1) and compact answers from adapters
 * that ignore the spaces setting (the reason "0100" used to be rejected).
 */
public class Elm327ProtocolTest {

    @Test
    public void compactSupportResponseIsParsed() {
        byte[] data = Elm327Client.parseMode01("4100BE3FA813", 0x00);
        assertNotNull("compact 0100 response must parse", data);
        assertEquals(4, data.length);
        assertEquals((byte) 0xBE, data[0]);
        assertEquals((byte) 0x3F, data[1]);
        assertEquals((byte) 0xA8, data[2]);
        assertEquals((byte) 0x13, data[3]);

        Set<Integer> supported = new HashSet<>();
        Elm327Client.parseSupported(data, 0x00, supported);
        assertEquals(true, supported.contains(0x0C));
        assertEquals(true, supported.contains(0x0D));
        assertEquals(false, supported.contains(0x02));
    }

    @Test
    public void spacedSupportResponseWithCanHeaderIsParsed() {
        byte[] data = Elm327Client.parseMode01("7E8 06 41 00 BE 3F A8 13", 0x00);
        assertNotNull(data);
        assertEquals(4, data.length);
        assertEquals((byte) 0xBE, data[0]);
    }

    @Test
    public void compactLiveDataResponseIsParsed() {
        byte[] rpm = Elm327Client.parseMode01("410C1AF8", 0x0C);
        assertNotNull(rpm);
        assertEquals(1726.0, Elm327Client.decodePid(0x0C, rpm), 0.001);
    }

    @Test
    public void compactDtcResponseIsParsed() {
        assertEquals("[P0133, P0134]",
                Elm327Client.parseDtcResponse("4301330134").toString());
    }

    @Test
    public void dtcResponseWithHeaderAndLengthByteIsParsed() {
        assertEquals("[P0133]",
                Elm327Client.parseDtcResponse("7E8 06 43 01 33 00 00 00").toString());
    }

    @Test
    public void noDataIsNotAnError() {
        assertEquals("[]", Elm327Client.parseDtcResponse("NO DATA").toString());
        assertNull(Elm327Client.parseMode01("NO DATA", 0x00));
    }

    @Test
    public void vinParsersStillWork() {
        String canVin = "7E8 10 14 49 02 01 31 44 34\n"
                + "7E8 21 47 50 30 30 52 35 35\n"
                + "7E8 22 42 31 32 33 34 35 36";
        assertEquals("1D4GP00R55B123456", Elm327Client.parseVin(canVin));

        String klineVin = "48 6B 10 49 02 01 31 44 34\n"
                + "48 6B 10 49 02 02 47 50 30 30 52\n"
                + "48 6B 10 49 02 03 35 35 42 31 32\n"
                + "48 6B 10 49 02 04 33 34 35 36";
        assertEquals("1D4GP00R55B123456", Elm327Client.parseVin(klineVin));
    }

    @Test
    public void multiFrameDtcResponseIsParsed() {
        List<String> codes = Elm327Client.parseDtcResponse(
                "0: 43 01 33 01 34 01 35 01\n1: 36 04 20 00 00 00 00 00");
        assertEquals("[P0133, P0134, P0135, P0136, P0420]", codes.toString());
    }

    @Test
    public void readinessResponseIsParsed() {
        Elm327Client.Readiness r = Elm327Client.parseReadiness("41 01 82 07 65 04");
        assertNotNull(r);
        assertEquals(true, r.milOn);
        assertEquals(2, r.dtcCount);
        assertEquals(Arrays.asList("سیستم سوخت", "EGR"), r.ready);
        assertEquals(Arrays.asList("نقص احتراق (Misfire)", "اجزای جامع"), r.notReady);

        Elm327Client.Readiness off = Elm327Client.parseReadiness("41 01 00 07 65 00");
        assertNotNull(off);
        assertEquals(false, off.milOn);
        assertEquals(0, off.dtcCount);
    }

    @Test
    public void pendingAndPermanentDtcResponsesAreParsed() {
        assertEquals("[P0133, P0134]",
                Elm327Client.parseDtcResponse("47 01 33 01 34", 0x47).toString());
        assertEquals("[P0420]",
                Elm327Client.parseDtcResponse("7E8 06 4A 04 20 00 00 00", 0x4A).toString());
    }

    @Test
    public void freezeFrameAndNewSensorsAreParsed() {
        byte[] rpm = Elm327Client.parseMode02("42 0C 00 1A F8", 0x0C);
        assertNotNull(rpm);
        assertEquals(1726.0, Elm327Client.decodePid(0x0C, rpm), 0.001);

        byte[] cat = Elm327Client.parseMode02("42 3C 00 0C 1A", 0x3C);
        assertNotNull(cat);
        assertEquals(269.8, Elm327Client.decodePid(0x3C, cat), 0.01);

        byte[] o2 = Elm327Client.parseMode02("42 13 00 80", 0x13);
        assertNotNull(o2);
        assertEquals(0.64, Elm327Client.decodePid(0x13, o2), 0.001);

        assertEquals(50.0, Elm327Client.decodePid(0x2D, new byte[]{(byte) 0x80}), 0.5);
    }
}
