import com.linbit.linstor.dbdrivers.DatabaseDriverInfo.DatabaseType;
import com.linbit.linstor.dbdrivers.DatabaseTable;
import com.linbit.linstor.dbdrivers.DbEngine;
import com.linbit.linstor.dbdrivers.PropsDbDriver;
import com.linbit.linstor.dbdrivers.interfaces.PropsDatabaseDriver.PropsDbEntry;
import com.linbit.linstor.dbdrivers.interfaces.updater.SingleColumnDatabaseDriver;
import com.linbit.linstor.dbdrivers.k8s.crd.K8sCrdEngine;
import com.linbit.linstor.dbdrivers.k8s.crd.LinstorCrd;
import com.linbit.linstor.logging.ErrorReporter;
import com.linbit.linstor.transaction.K8sCrdTransaction;
import com.linbit.linstor.transaction.manager.TransactionMgrK8sCrd;

import java.lang.reflect.Proxy;
import java.util.Map;
import com.google.inject.Provider;

public class PropsPersistenceTest
{
    private static final String INSTANCE = "/RESOURCEDEFINITIONS/TEST";
    private static final String KEY = "DrbdOptions/Resource/quorum";

    public static void main(String[] args) throws Exception
    {
        CaptureTransaction transaction = new CaptureTransaction();
        TransactionMgrK8sCrd manager = proxy(TransactionMgrK8sCrd.class, (method, arguments) -> {
            if (method.equals("getTransaction")) return transaction;
            throw new AssertionError(method);
        });
        ErrorReporter reporter = proxy(ErrorReporter.class, (method, arguments) -> null);
        Provider<TransactionMgrK8sCrd> managerProvider = () -> manager;
        DbEngine engine = new K8sCrdEngine(reporter, managerProvider, null);
        PropsDbDriver driver = new PropsDbDriver(null, reporter, engine, null);

        driver.getValueDriver().update(new PropsDbEntry(INSTANCE, KEY, "off"), "majority");
        assertValue("Kubernetes CRD value", "majority", transaction.data.get("PROP_VALUE"));
        assertValue("Kubernetes CRD instance", INSTANCE, transaction.data.get("PROPS_INSTANCE"));
        assertValue("Kubernetes CRD key", KEY, transaction.data.get("PROP_KEY"));

        driver.getValueDriver().update(new PropsDbEntry(INSTANCE, KEY, "majority"), "off");
        assertValue("Kubernetes CRD reverse update", "off", transaction.data.get("PROP_VALUE"));
        for (DatabaseType type : new DatabaseType[] {DatabaseType.SQL, DatabaseType.ETCD})
        {
            checkOtherBackend(type, reporter);
        }
        System.out.println("PASS: Kubernetes CRD serialization and SQL/etcd update contracts");
    }

    private static void checkOtherBackend(DatabaseType type, ErrorReporter reporter) throws Exception
    {
        DbEngine engine = proxy(DbEngine.class, (method, arguments) -> {
            if (method.equals("getType")) return type;
            if (method.equals("generateSingleColumnDriver"))
            {
                return (SingleColumnDatabaseDriver<PropsDbEntry, String>) (entry, value) -> {
                    assertValue(type + " old value", "off", entry.propValue);
                    assertValue(type + " new value", "majority", value);
                };
            }
            throw new AssertionError(method);
        });
        new PropsDbDriver(null, reporter, engine, null).getValueDriver()
            .update(new PropsDbEntry(INSTANCE, KEY, "off"), "majority");
    }

    private static void assertValue(String label, Object expected, Object actual)
    {
        if (!expected.equals(actual)) throw new AssertionError(label + ": expected " + expected + ", got " + actual);
    }

    private interface Handler
    {
        Object invoke(String method, Object[] arguments) throws Throwable;
    }

    private static <T> T proxy(Class<T> type, Handler handler)
    {
        return type.cast(Proxy.newProxyInstance(type.getClassLoader(), new Class<?>[] {type},
            (object, method, arguments) -> handler.invoke(method.getName(), arguments)));
    }

    private static class CaptureTransaction extends K8sCrdTransaction
    {
        Map<String, Object> data;

        CaptureTransaction()
        {
            super(null, null, null, null);
        }

        @Override
        public void replace(DatabaseTable table, LinstorCrd<?> crd)
        {
            data = crd.getSpec().asRawParameters();
        }
    }
}
