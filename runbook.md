<!-- Copyright kubernetes-mixin Authors
SPDX-License-Identifier: Apache-2.0

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License. -->

# Kubernetes Alert Runbooks

Runbooks for the OTel alerts, generated when `_config.queryTypes.otel.enabled` is `true`, are in [OpenTelemetry Alert Runbooks](#opentelemetry-alert-runbooks) below.

As Rob Ewaschuk [puts it](https://docs.google.com/document/d/199PqyG3UsyXlwieHaqbGiWVa8eMWi8zzAn0YfcApr8Q/edit#):

> Playbooks (or runbooks) are an important part of an alerting system; it's best to have an entry for each alert or family of alerts that catch a symptom, which can further explain what the alert means and how it might be addressed.

It is a recommended practice that you add an annotation of "runbook" to every prometheus alert with a link to a clear description of it's meaning and suggested remediation or mitigation. While some problems will require private and custom solutions, most common problems have common solutions. In practice, you'll want to automate many of the procedures (rather than leaving them in a wiki), but even a self-correcting problem should provide an explanation as to what happened and why to observers.

Matthew Skelton & Rob Thatcher have an excellent [run book template](https://github.com/SkeltonThatcher/run-book-template). This template will help teams to fully consider most aspects of reliably operating most interesting software systems, if only to confirm that "this section definitely does not apply here" - a valuable realization.

This page collects this repositories alerts and begins the process of describing what they mean and how it might be addressed. Links from alerts to this page are added [automatically](https://github.com/kubernetes-sigs/kubernetes-mixin/blob/master/lib/add-runbook-links.libsonnet).

### Group Name: "kubernetes-absent"

##### Alert Name: "KubeAPIDown"
+ *Message*: `KubeAPI has disappeared from Prometheus target discovery.`
+ *Severity*: critical
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeapidown/)

##### Alert Name: "KubeAPIInstanceUnreachable"
+ *Message*: `A KubeAPI instance has been unreachable for more than 15 minutes.`
+ *Severity*: warning

##### Alert Name: "KubeControllerManagerDown"
+ *Message*: `KubeControllerManager has disappeared from Prometheus target discovery.`
+ *Severity*: critical
+ *Runbook*: [Link](https://coreos.com/tectonic/docs/latest/troubleshooting/controller-recovery.html#recovering-a-controller-manager)

##### Alert Name: "KubeControllerManagerInstanceUnreachable"
+ *Message*: `A KubeControllerManager instance has been unreachable for more than 15 minutes.`
+ *Severity*: warning

##### Alert Name: KubeSchedulerDown
+ *Message*: `KubeScheduler has disappeared from Prometheus target discovery`
+ *Severity*: critical
+ *Runbook*: [Link](https://coreos.com/tectonic/docs/latest/troubleshooting/controller-recovery.html#recovering-a-scheduler)

##### Alert Name: "KubeSchedulerInstanceUnreachable"
+ *Message*: `A KubeScheduler instance has been unreachable for more than 15 minutes.`
+ *Severity*: warning

##### Alert Name: KubeletDown
+ *Message*: `Kubelet has disappeared from Prometheus target discovery.`
+ *Severity*: critical
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletdown/)

##### Alert Name: "KubeletInstanceUnreachable"
+ *Message*: `A Kubelet instance has been unreachable for more than 15 minutes.`
+ *Severity*: warning

##### Alert Name: KubeProxyDown
+ *Message*: `KubeProxy has disappeared from Prometheus target discovery`
+ *Severity*: critical
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeproxydown/)

##### Alert Name: "KubeProxyInstanceUnreachable"
+ *Message*: `A KubeProxy instance has been unreachable for more than 15 minutes.`
+ *Severity*: warning

### Group Name: kubernetes-apps

##### Alert Name: KubePodCrashLooping
+ *Message*: `{{ $labels.namespace }}/{{ $labels.pod }} ({{ $labels.container }}) is restarting {{ printf \"%.2f\" $value }} / second`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubepodcrashlooping/)

##### Alert Name: "KubePodNotReady"
+ *Message*: `{{ $labels.namespace }}/{{ $labels.pod }} is not ready.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubepodnotready/)

##### Alert Name: "KubeDeploymentGenerationMismatch"
+ *Message*: `Deployment {{ $labels.namespace }}/{{ $labels.deployment }} generation mismatch`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubedeploymentgenerationmismatch/)

##### Alert Name: "KubeDeploymentReplicasMismatch"
+ *Message*: `Deployment {{ $labels.namespace }}/{{ $labels.deployment }} replica mismatch`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubedeploymentreplicasmismatch/)

##### Alert Name: "KubeDeploymentRolloutStuck"
+ *Message*: `Rollout of deployment {{ $labels.namespace }}/{{ $labels.deployment }} is not progressing`
+ *Severity*: warning

##### Alert Name: "KubeStatefulSetReplicasMismatch"
+ *Message*: `StatefulSet {{ $labels.namespace }}/{{ $labels.statefulset }} replica mismatch`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubestatefulsetreplicasmismatch/)

##### Alert Name: "KubeStatefulSetGenerationMismatch"
+ *Message*: `StatefulSet {{ $labels.namespace }}/{{ $labels.statefulset }} generation mismatch`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubestatefulsetgenerationmismatch/)

##### Alert Name: "KubeDaemonSetRolloutStuck"
+ *Message*: `Only {{$value | humanizePercentage }} of desired pods scheduled and ready for daemon set {{$labels.namespace}}/{{$labels.daemonset}}`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubedaemonsetrolloutstuck/)

##### Alert Name: "KubeContainerWaiting"
+ *Message*: `{{ $labels.namespace }}/{{ $labels.pod }} ({{ $labels.container }}) is in waiting state.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubecontainerwaiting/)

##### Alert Name: "KubeDaemonSetNotScheduled"
+ *Message*: `A number of pods of daemonset {{$labels.namespace}}/{{$labels.daemonset}} are not scheduled.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubedaemonsetnotscheduled/)

##### Alert Name: "KubeStatefulSetUpdateNotRolledOut"
+ *Message*: `StatefulSet {{ $labels.namespace }}/{{ $labels.statefulset }} update has not been rolled out.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubestatefulsetupdatenotrolledout/)

##### Alert Name: "KubeHpaReplicasMismatch"
+ *Message*: `'HPA {{ $labels.namespace }}/{{ $labels.horizontalpodautoscaler }} has not matched the desired number of replicas for longer than 15 minutes.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubehpareplicasmismatch/)

##### Alert Name: "KubeHpaMaxedOut"
+ *Message*: `HPA {{ $labels.namespace }}/{{ $labels.horizontalpodautoscaler }} has been running at max replicas for longer than 15 minutes.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubehpamaxedout/)

##### Alert Name: "KubeDaemonSetMisScheduled"
+ *Message*: `A number of pods of daemonset {{$labels.namespace}}/{{$labels.daemonset}} are running where they are not supposed to run.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubedaemonsetmisscheduled/)

##### Alert Name: "KubeJobNotCompleted"
+ *Message*: `Job {{ $labels.namespace }}/{{ $labels.job_name }} is taking more than {{ "%(kubeJobTimeoutDuration)s" | humanizeDuration }} to complete.`
+ *Severity*: warning
+ *Action*: Check the job using `kubectl describe job <job>` and look at the pod logs using `kubectl logs <pod>` for further information.

##### Alert Name: "KubeJobFailed"
+ *Message*: `Job {{ $labels.namespace }}/{{ $labels.job_name }} failed to complete.`
+ *Severity*: warning
+ *Action*: Check the job using `kubectl describe job <job>` and look at the pod logs using `kubectl logs <pod>` for further information.
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubejobfailed/)

##### Alert Name: "KubePdbNotEnoughHealthyPods"
+ *Message*: `PDB {{ $labels.namespace }}/{{ $labels.poddisruptionbudget }} expects {{ $value }} more healthy pods. The desired number of healthy pods has not been met for at least 15m.`
+ *Severity*: warning
+ *Action*: Check the status of the PDB using `kubectl get poddisruptionbudgets <pdb> -o yaml` and compare `status.currentHealthy` with `status.desiredHealthy`. Check the Kubernetes documentation for more information about [pod distruptions](https://kubernetes.io/docs/concepts/workloads/pods/disruptions/).
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubepdbnotenoughhealthypods/)

### Group Name: "kubernetes-resources"

##### Alert Name: "KubeCPUOvercommit"
+ *Message*: `Cluster has overcommitted CPU resource requests for Pods and cannot tolerate node failure.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubecpuovercommit/)

##### Alert Name: "KubeMemoryOvercommit"
+ *Message*: `Cluster has overcommitted memory resource requests for Pods and cannot tolerate node failure.`
+ *Severity*: warning

##### Alert Name: "KubeCPUQuotaOvercommit"
+ *Message*: `Cluster has overcommitted CPU resource requests for Namespaces.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubecpuquotaovercommit/)

##### Alert Name: "KubeMemoryQuotaOvercommit"
+ *Message*: `Cluster has overcommitted memory resource requests for Namespaces.`
+ *Severity*: warning

##### Alert Name: "KubeQuotaAlmostFull"
+ *Message*: `{{ $value | humanizePercentage }} usage of {{ $labels.resource }} in namespace {{ $labels.namespace }}.`
+ *Severity*: info
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubequotaalmostfull/)

##### Alert Name: "KubeQuotaFullyUsed"
+ *Message*: `{{ $value | humanizePercentage }} usage of {{ $labels.resource }} in namespace {{ $labels.namespace }}.`
+ *Severity*: info
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubequotafullyused/)

##### Alert Name: "KubeQuotaExceeded"
+ *Message*: `{{ $value | humanizePercentage }} usage of {{ $labels.resource }} in namespace {{ $labels.namespace }}.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubequotaexceeded/)

##### Alert Name: "CPUThrottlingHigh"
+ *Message*: `Processes experience elevated CPU throttling.`
+ *Severity*: info
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/cputhrottlinghigh/)

### Group Name: "kubernetes-storage"

##### Alert Name: "KubePersistentVolumeFillingUp"
+ *Message*: `The persistent volume claimed by {{ $labels.persistentvolumeclaim }} in namespace {{ $labels.namespace }} has {{ $value | humanizePercentage }} free.`
+ *Severity*: critical
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubepersistentvolumefillingup/)

##### Alert Name: "KubePersistentVolumeFillingUp"
+ *Message*: `Based on recent sampling, the persistent volume claimed by {{ $labels.persistentvolumeclaim }} in namespace {{ $labels.namespace }} is expected to fill up within four days.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubepersistentvolumefillingup/)

##### Alert Name: "KubePersistentVolumeInodesFillingUp"
+ *Message*: `PersistentVolume is filling up.`

##### Alert Name: "KubePersistentVolumeErrors"
+ *Message*: `PersistentVolume is having issues with provisioning.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubepersistentvolumeerrors/)

### Group Name: "kubernetes-system"

##### Alert Name: "KubeNodeNotReady"
+ *Message*: `{{ $labels.node }} has been unready for more than 15 minutes.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubenodenotready/)

##### Alert Name: "KubeNodePressure"
+ *Message*: `{{ $labels.node }} has active Condition {{ $labels.condition }}. This is caused by resource usage exceeding eviction thresholds.`
+ *Severity*: info
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubenodepressure/)

##### Alert Name: "KubeNodeUnreachable"
+ *Message*: `{{ $labels.node }} is unreachable and some workloads may be rescheduled.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubenodeunreachable/)

##### Alert Name: "KubeletTooManyPods"
+ *Message*: `Kubelet '{{ $labels.node }}' is running at {{ $value | humanizePercentage }} of its Pod capacity.`
+ *Severity*: info
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubelettoomanypods/)

##### Alert Name: "KubeNodeReadinessFlapping"
+ *Message*: `The readiness status of node {{ $labels.node }} has changed {{ $value }} times in the last 15 minutes.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubenodereadinessflapping/)

##### Alert Name: "KubeNodeEviction"
+ *Message*: `Node {{ $labels.node }} is evicting Pods due to {{ $labels.eviction_signal }}. Eviction occurs when eviction thresholds are crossed, typically caused by Pods exceeding RAM/ephemeral-storage limits.`
+ *Severity*: info
+ *Runbook*: [Link](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/master/runbook.md#alert-name-kubenodeeviction)

##### Alert Name: "KubeletPlegDurationHigh"
+ *Message*: `The Kubelet Pod Lifecycle Event Generator has a 99th percentile duration of {{ $value }} seconds on node {{ $labels.node }}.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletplegdurationhigh/)

##### Alert Name: "KubeletPodStartUpLatencyHigh"
+ *Message*: `Kubelet Pod startup 99th percentile latency is {{ $value }} seconds on node {{ $labels.node }}.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletpodstartuplatencyhigh/)

##### Alert Name: "KubeletClientCertificateExpiration"
+ *Message*: `Client certificate for Kubelet on node {{ $labels.node }} expires in 7 days.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletclientcertificateexpiration/)

##### Alert Name: "KubeletClientCertificateExpiration"
+ *Message*: `Client certificate for Kubelet on node {{ $labels.node }} expires in 1 day.`
+ *Severity*: critical
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletclientcertificateexpiration/)

##### Alert Name: "KubeletServerCertificateExpiration"
+ *Message*: `Server certificate for Kubelet on node {{ $labels.node }} expires in 7 days.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletservercertificateexpiration/)

##### Alert Name: "KubeletServerCertificateExpiration"
+ *Message*: `Server certificate for Kubelet on node {{ $labels.node }} expires in 1 day.`
+ *Severity*: critical
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletservercertificateexpiration/)

##### Alert Name: "KubeletClientCertificateRenewalErrors"
+ *Message*: `Kubelet on node {{ $labels.node }} has failed to renew its client certificate ({{ $value | humanize }} errors in the last 15 minutes).`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletclientcertificaterenewalerrors/)

##### Alert Name: "KubeletServerCertificateRenewalErrors"
+ *Message*: `Kubelet on node {{ $labels.node }} has failed to renew its server certificate ({{ $value | humanize }} errors in the last 5 minutes).`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeletservercertificaterenewalerrors/)

##### Alert Name: "KubeVersionMismatch"
+ *Message*: `There are {{ $value }} different versions of Kubernetes components running.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeversionmismatch/)

##### Alert Name: "KubeClientErrors"
+ *Message*: `Kubernetes API server client '{{ $labels.job }}/{{ $labels.instance }}' is experiencing {{ $value | humanizePercentage }} errors.'`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeclienterrors/)

##### Alert Name: "KubeClientCertificateExpiration"
+ *Message*: `A client certificate used to authenticate to the apiserver is expiring in less than 7 days.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeclientcertificateexpiration/)

##### Alert Name: "KubeClientCertificateExpiration"
+ *Message*: `A client certificate used to authenticate to the apiserver is expiring in less than 1 day.`
+ *Severity*: critical
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeclientcertificateexpiration/)

##### Alert Name: "KubeAPITerminatedRequests"
+ *Message*: `The apiserver has terminated {{ $value | humanizePercentage }} of its incoming requests.`
+ *Severity*: warning
+ *Action*: Use the `apiserver_flowcontrol_rejected_requests_total` metric to determine which flow schema is throttling the traffic to the API Server. The flow schema also provides information on the affected resources and subjects.
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeapiterminatedrequests/)

##### Alert Name: "KubeAggregatedAPIErrors"
+ *Message*: `Kubernetes aggregated API has reported errors.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeaggregatedapierrors/)

##### Alert Name: "KubeAggregatedAPIDown"
+ *Message*: `Kubernetes aggregated API is down.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeaggregatedapidown/)

### Group Name: "kube-apiserver-slos"

##### Alert Name: "KubeAPIErrorBudgetBurn"
+ *Message*: `The API server is burning too much error budget.`
+ *Severity*: warning
+ *Runbook*: [Link](https://runbooks.prometheus-operator.dev/runbooks/kubernetes/kubeapierrorbudgetburn/)

## Other Kubernetes Runbooks and troubleshooting
+ [Troubleshoot Clusters](https://kubernetes.io/docs/tasks/debug-application-cluster/debug-cluster/)
+ [Cloud.gov Kubernetes Runbook](https://landing.app.cloud.gov/docs/ops/runbook/troubleshooting-kubernetes/)
+ [Recover a Broken Cluster](https://codefresh.io/Kubernetes-Tutorial/recover-broken-kubernetes-cluster/)

# OpenTelemetry Alert Runbooks

These alerts are generated only when `_config.queryTypes.otel.enabled` is `true`. They are built on OpenTelemetry receiver metrics rather than kube-state-metrics, so they are separate from, and not interchangeable with, the alerts above.

Node condition alerts read `k8s.node.condition_<name>` from the [k8sclusterreceiver](https://github.com/open-telemetry/opentelemetry-collector-contrib/blob/v0.153.0/receiver/k8sclusterreceiver), which emits one metric per entry in `node_conditions_to_report` (default `[Ready]`). A condition absent from that list produces no metric at all, not a zero, so if one of these alerts never fires, check the collector config first. Values are `1` for True, `0` for False and `-1` for Unknown.

### Group Name: "k8s.node_component.kubelet"

##### Alert Name: "K8sNodeNotReady"
+ *Message*: `{{ $labels.k8s_node_name }} has been unready for more than 15 minutes.`
+ *Severity*: warning
+ *Runbook*: [Link](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/master/runbook.md#alert-name-k8snodenotready)

**Meaning.** The node has not reported `Ready` for more than 15 minutes, so it cannot host new pods. This alert covers both `False` (the kubelet reports it is unhealthy) and `Unknown` (the kubelet has stopped reporting at all, which usually means the node is unreachable rather than unhealthy). Check the metric value to tell them apart: `0` is False, `-1` is Unknown.

**Impact.** Workloads already on the node may be evicted and rescheduled elsewhere. Cluster capacity is reduced until the node recovers.

**Diagnosis.**

```shell
kubectl get node $NODE -o yaml
```

The `status.conditions` entry for `Ready` carries the reason and message — API timeouts, kubelet connectivity problems, or a kubelet that has stopped posting status. `kubectl describe node $NODE` also shows recent events.

**Mitigation.** Resolve the underlying cause (restart the kubelet, repair networking, or replace the instance). If the node will not return, delete it so the control plane stops scheduling against it.

See also [Node Conditions](https://kubernetes.io/docs/concepts/architecture/nodes/#condition) and [Node Problem Detector](https://github.com/kubernetes/node-problem-detector).

##### Alert Name: "K8sNodeMemoryPressure"
+ *Message*: `{{ $labels.k8s_node_name }} has an active MemoryPressure Condition. Available memory has fallen below the eviction threshold and the kubelet may start evicting pods.`
+ *Severity*: info
+ *Runbook*: [Link](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/master/runbook.md#alert-name-k8snodememorypressure)

**Meaning.** Available memory on the node has fallen below the kubelet's eviction threshold (`memory.available`, default `100Mi`).

**Impact.** The kubelet evicts pods to reclaim memory. Pods managed by a Deployment or StatefulSet are recreated elsewhere; bare pods are not.

**Diagnosis.**

```shell
kubectl describe node $NODE
kubectl top pods --all-namespaces --sort-by=memory
```

Look for pods without memory limits, or requests set well below actual usage.

**Mitigation.** Evict or resize the largest consumers, set memory limits on workloads that lack them, or add capacity to the node pool.

##### Alert Name: "K8sNodeDiskPressure"
+ *Message*: `{{ $labels.k8s_node_name }} has an active DiskPressure Condition. Available disk space or inodes have fallen below the eviction threshold; the kubelet will garbage collect images and may start evicting pods.`
+ *Severity*: info
+ *Runbook*: [Link](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/master/runbook.md#alert-name-k8snodediskpressure)

**Meaning.** Free disk space or inodes have fallen below the kubelet's eviction thresholds (`nodefs.available` 10%, `nodefs.inodesFree` 5%, `imagefs.available` 15% by default).

**Impact.** The kubelet reclaims node-level resources first — unused container images and dead containers — and only evicts pods if that is not enough.

**Diagnosis.**

```shell
kubectl describe node $NODE
```

On the node itself, identify what is consuming the filesystem: container logs, images, or emptyDir volumes.

**Mitigation.** Image and container garbage collection usually clears this without intervention. If it recurs, cap container log size, move emptyDir workloads to persistent volumes, or grow the disk.

##### Alert Name: "K8sNodePIDPressure"
+ *Message*: `{{ $labels.k8s_node_name }} has an active PIDPressure Condition. The number of processes on the node is approaching the limit and the kubelet may start evicting pods.`
+ *Severity*: info
+ *Runbook*: [Link](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/master/runbook.md#alert-name-k8snodepidpressure)

**Meaning.** Available process IDs on the node have fallen below the kubelet's eviction threshold. Unlike memory and disk, there is nothing for the kubelet to reclaim at node level, so it evicts pods directly.

**Impact.** Pods are evicted. New processes on the node may fail to start.

**Diagnosis.**

```shell
kubectl describe node $NODE
```

On the node, find the workload creating processes faster than it reaps them — typically a container missing an init process, leaving zombies behind.

**Mitigation.** Restart or fix the offending workload. Set `pod-max-pids` on the kubelet, or a PID resource limit on the workload, to stop one pod exhausting the node.

##### Alert Name: "K8sNodeEviction"
+ *Message*: `Node {{ $labels.k8s_node_name }} has evicted {{ $value }} pod(s) in the last 15 minutes.`
+ *Severity*: info
+ *Runbook*: [Link](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/master/runbook.md#alert-name-k8snodeeviction)

**Meaning.** Pods on the node newly report the status reason `Evicted` (`k8s.pod.status_reason` of `1`, from the k8sclusterreceiver). The kubelet evicts pods when a resource such as memory, disk or PIDs reaches an eviction threshold. A pod can also be evicted when the scheduler preempts it to place a pod with a higher priority class, for example a DaemonSet pod or one with a node selector. The metric is disabled by default; if the alert never fires, enable it.

**Impact.** The pod is terminated and its phase is set to `Failed`. A Deployment or StatefulSet creates a replacement. The evicted Pod object stays until it is deleted.

**Diagnosis.**

```shell
kubectl get pods -A --field-selector=spec.nodeName=$NODE,status.phase=Failed
kubectl describe pod $POD -n $NAMESPACE
kubectl describe node $NODE
```

The node's conditions show which pressure was active. See the pressure alerts above.

**Mitigation.** Fix the pressure on the node. Set memory limits and requests on workloads that lack them, or add capacity. Delete evicted pods once investigated.

##### Alert Name: "K8sNodeTooManyPods"
+ *Message*: `Node {{ $labels.k8s_node_name }} is running {{ $value | humanizePercentage }} of its pod limit.`
+ *Severity*: info
+ *Runbook*: [Link](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/master/runbook.md#alert-name-k8snodetoomanypods)

**Meaning.** Active pods (Pending or Running) on the node are above 95% of its pod limit, the kubelet's `maxPods`. The limit is `k8s.node.allocatable_pods`, which the k8sclusterreceiver emits only if `pods` is in `allocatable_types_to_report`.

**Impact.** The node cannot take many more pods. New pods go to other nodes, or stay unscheduled if none have room.

**Diagnosis.**

```shell
kubectl get node $NODE -o jsonpath='{.status.allocatable.pods}'
kubectl get pods -A --field-selector=spec.nodeName=$NODE,status.phase!=Succeeded,status.phase!=Failed --no-headers | wc -l
```

**Mitigation.** Add nodes or spread workloads. Raise `maxPods` on the kubelet only if the node and its network can carry more pods.
