/*
Copyright 2022 Flant JSC

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
*/

package certs

import (
	"encoding/json"
	"testing"

	"github.com/deckhouse/deckhouse/pkg/log"
	chcrt "github.com/deckhouse/module-sdk/common-hooks/tls-certificate"
	"github.com/deckhouse/module-sdk/pkg"
	patchablevalues "github.com/deckhouse/module-sdk/pkg/patchable-values"
	"github.com/deckhouse/sds-replicated-volume/hooks/go/consts"
	tlscertificate "github.com/deckhouse/sds-replicated-volume/hooks/go/tls-certificate"
	v1 "k8s.io/api/core/v1"
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
	"k8s.io/client-go/dynamic"
	"sigs.k8s.io/controller-runtime/pkg/client"
	"sigs.k8s.io/controller-runtime/pkg/client/fake"
)

func TestWebhookCertHookReusesExistingServingSecret(t *testing.T) {
	servingSecret := &v1.Secret{
		ObjectMeta: metav1.ObjectMeta{Name: "webhooks-https-certs", Namespace: consts.ModuleNamespace},
		Data: map[string][]byte{
			"ca.crt":  []byte("existing CA"),
			"tls.crt": []byte("existing certificate"),
			"tls.key": []byte("existing key"),
		},
	}
	kube := hookKubernetesClient{Client: fake.NewClientBuilder().WithObjects(servingSecret).Build()}
	values, err := patchablevalues.NewPatchableValues(nil)
	if err != nil {
		t.Fatal(err)
	}

	hook := tlscertificate.GenManualSelfSignedTLS(WebhookCertConfigs())
	for range 2 {
		input := &pkg.HookInput{DC: hookDependencies{kube: kube}, Values: values, Logger: log.Default()}
		if err := hook(t.Context(), input); err != nil {
			t.Fatal(err)
		}
	}

	patches := values.GetPatches()
	if len(patches) != 2 {
		t.Fatalf("expected one values update per run, got %d", len(patches))
	}
	want := chcrt.CertValues{CA: "existing CA", Crt: "existing certificate", Key: "existing key"}
	for _, patch := range patches {
		var got chcrt.CertValues
		if err := json.Unmarshal(patch.Value, &got); err != nil {
			t.Fatal(err)
		}
		if patch.Path != "/sdsReplicatedVolume/internal/customWebhookCert" || got != want {
			t.Fatal("hook did not preserve the webhook certificate and its CA")
		}
	}
}

type hookDependencies struct {
	pkg.DependencyContainer
	kube pkg.KubernetesClient
}

func (d hookDependencies) GetK8sClient(...pkg.KubernetesOption) (pkg.KubernetesClient, error) {
	return d.kube, nil
}

type hookKubernetesClient struct {
	client.Client
}

func (hookKubernetesClient) Dynamic() dynamic.Interface {
	panic("unexpected dynamic client request")
}
