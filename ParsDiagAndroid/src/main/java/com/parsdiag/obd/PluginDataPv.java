package com.parsdiag.obd;

import com.parsdiag.ecu.EcuDataPv;

/**
 * Process variable for plugin data
 * - key attribute is mnemonic
 * - toString returns key value
 */
public class PluginDataPv extends EcuDataPv
{
    PluginDataPv()
    {
        super();
        this.setKeyAttribute(FID_MNEMONIC);
    }

    @Override
    public String toString()
    {
        return getKeyValue().toString();
    }
}
