import com.google.inject.Provider;
import com.linbit.linstor.ControllerK8sCrdDatabase;
import com.linbit.linstor.dbdrivers.PropsDbDriver;
import com.linbit.linstor.dbdrivers.interfaces.PropsDatabaseDriver.PropsDbEntry;
import com.linbit.linstor.dbdrivers.k8s.K8sCachingClient;
import com.linbit.linstor.dbdrivers.k8s.K8sResourceClient;
import com.linbit.linstor.dbdrivers.k8s.crd.K8sCrdEngine;
import com.linbit.linstor.logging.ErrorReporter;
import com.linbit.linstor.transaction.ControllerK8sCrdTransactionMgr;
import com.linbit.linstor.transaction.manager.TransactionMgrK8sCrd;
import io.fabric8.kubernetes.client.KubernetesClient;
import io.fabric8.kubernetes.client.KubernetesClientBuilder;

import java.lang.reflect.Proxy;
import java.util.HashMap;
import java.util.Map;

public class PropsKubernetesIntegrationTest
{
    private static final String INSTANCE = "/RESOURCEDEFINITIONS/TEST";
    private static final String KEY = "DrbdOptions/Resource/quorum";

    @SuppressWarnings({"rawtypes", "unchecked"})
    public static void main(String[] args) throws Exception
    {
        if (args.length != 2) throw new IllegalArgumentException("Expected operation and value");
        try (KubernetesClient client = new KubernetesClientBuilder().build())
        {
            Map<Class<?>, K8sResourceClient<?>> clients = new HashMap<>();
            ControllerK8sCrdDatabase database = proxy(ControllerK8sCrdDatabase.class, (method, arguments) -> {
                if (method.equals("getClient")) return client;
                if (method.equals("getMaxRollbackEntries")) return 100;
                if (method.equals("getCachingClient"))
                {
                    Class type = (Class) arguments[0];
                    return clients.computeIfAbsent(type, ignored -> new K8sCachingClient(client.resources(type)));
                }
                throw new AssertionError(method);
            });
            ErrorReporter reporter = proxy(ErrorReporter.class, (method, arguments) -> null);
            ControllerK8sCrdTransactionMgr manager = new ControllerK8sCrdTransactionMgr(database);
            Provider<TransactionMgrK8sCrd> managerProvider = () -> manager;
            PropsDbDriver driver = new PropsDbDriver(null, reporter,
                new K8sCrdEngine(reporter, managerProvider, () -> database), null);
            switch (args[0])
            {
                case "create":
                    driver.create(new PropsDbEntry(INSTANCE, KEY, args[1]));
                    manager.commit();
                    break;
                case "update":
                    driver.loadAll(null);
                    String oldValue = driver.loadCachedInstance(INSTANCE).get(KEY);
                    if (oldValue == null) throw new AssertionError("Missing existing property");
                    driver.getValueDriver().update(new PropsDbEntry(INSTANCE, KEY, oldValue), args[1]);
                    manager.commit();
                    break;
                case "read":
                    driver.loadAll(null);
                    String value = driver.loadCachedInstance(INSTANCE).get(KEY);
                    if (!args[1].equals(value)) throw new AssertionError("Expected " + args[1] + ", got " + value);
                    break;
                default:
                    throw new IllegalArgumentException("Unexpected operation: " + args[0]);
            }
            System.out.println("PASS: " + args[0] + " " + args[1]);
        }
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
}
