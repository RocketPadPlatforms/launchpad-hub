# Observing and debugging

You have no shell on the platform. You see your apps through the Argo CD web UI and, if you like, through an AI assistant connected to the MCP server. Both cover your namespaces `acme-*` and your Applications in `tenants-acme`. The assistant is read-only. In Argo CD you can also sync and delete your Applications and restart your workloads. Examples use the tenant `acme`.

## Argo CD

On Helium, open `https://argocd.helium.k8s.rpp.gmbh` (see [clusters/helium.md](clusters/helium.md)), sign in with "Customer login" and open an Application.

- **Resource tree.** Every object the Application created, with its health. An object that is not `Healthy` shows why in its details.
- **Details.** Select a resource for its status, its live manifest and the difference to what is in Git ("Diff").
- **Events.** Select a resource and open its "Events" tab. This is where refusals from the platform show up; see [Reading events](#reading-events).
- **Logs.** Select a pod and open "Logs" for the live output of a container. You can follow it, search it and choose the container.
- **Restart.** The resource menu of a Deployment, StatefulSet or DaemonSet has a "Restart" action that rolls its pods without a change in Git.

An Application can be `Synced` and still `Progressing` or `Degraded`: Synced means Argo CD applied what is in Git, and the health shows what the pods did with it.

### Known issue: "Resource not found in cluster"

Opening a resource of your Application, for example a pod, can show `Resource not found in cluster: <name>` instead of its details, and its logs do not load. The resource exists and runs; the resource tree and the health of each object are correct. This is a known issue on the platform side, and the operators know about it.

Until it is fixed, read logs, events and the state of a resource through the [assistant](#assistant-through-mcp).

## Assistant through MCP

The MCP server lets an AI assistant read pods, logs, events and resources of your namespaces `acme-*` and your Applications in `tenants-acme`. It cannot change anything and it cannot read Secrets. You sign in with your own account; the assistant sees what you can see. On Helium, the server is at `https://mcp.helium.k8s.rpp.gmbh/mcp` and the account page is at `https://accounts.helium.k8s.rpp.gmbh` (see [clusters/helium.md](clusters/helium.md)).

### Sign-in (OAuth)

There is no API key. Your MCP client signs you in with OAuth:

1. When you connect the server the first time (for example with `/mcp` in Claude Code or `/mcps` in OpenCode), the client opens your browser at the sign-in page of `https://accounts.helium.k8s.rpp.gmbh`.
2. You sign in with your platform account, the same one you use for Argo CD.
3. The browser returns to the client on your own computer (`http://localhost:9876` in the examples below; for Claude Desktop, to claude.ai), and the client keeps the token. When it expires, the client asks you to sign in again.

What your client needs:

- **Client ID `mcp`, no client secret.** The client must let you enter a client ID: the server does not register clients on its own (no dynamic client registration). A client that cannot use a given client ID cannot connect.
- **A free local port for the return** (Claude Code and OpenCode). The examples use port `9876`; no other program may use it during the sign-in.
- **Sign-in in the browser on the same computer** as the client.

If the sign-in fails with an error about "Allowed Client Scopes" (HTTP 403), the client tried to register itself instead of using the client ID `mcp`: check that your configuration has the client ID.

### Setting up your client

- **Claude Code:**

  ```bash
  claude mcp add --transport http helium https://mcp.helium.k8s.rpp.gmbh/mcp --client-id mcp --callback-port 9876
  ```

  Or share the server with everyone who works in your repository: put this in `.mcp.json` at the root of the repository and commit it:

  ```json
  {
    "mcpServers": {
      "helium": {
        "type": "http",
        "url": "https://mcp.helium.k8s.rpp.gmbh/mcp",
        "oauth": { "clientId": "mcp", "callbackPort": 9876 }
      }
    }
  }
  ```

  Then run `/mcp` in a session and sign in. All options are in the [Claude Code documentation](https://code.claude.com/docs/en/mcp).

- **Claude Desktop** (custom connector): add `https://mcp.helium.k8s.rpp.gmbh/mcp`, open the advanced settings and enter `mcp` as the OAuth client ID, with no secret.

- **OpenCode:** put this in the `opencode.json` of your project (or the global one), then run `/mcps`, select `helium` and sign in. The example repository commits it at its root: [rpp-tenant/opencode.json](https://github.com/RocketPadPlatforms/rpp-tenant/blob/main/opencode.json).

  ```jsonc
  {
    "$schema": "https://opencode.ai/config.json",
    "mcp": {
      "servers": {
        "helium": {
          "type": "remote",
          "url": "https://mcp.helium.k8s.rpp.gmbh/mcp",
          "oauth": { "client_id": "mcp", "callback_port": 9876 }
        }
      }
    }
  }
  ```

  Do not use `opencode mcp add` for this server: it writes the entry without the `oauth` block, and the sign-in is then refused. The options are described in the [OpenCode documentation](https://opencode.ai/docs/mcp-servers/).

### Asking questions

Name the namespaces in your questions: the assistant cannot list them. Ask "What is wrong with the pods in acme-web?", not "What is wrong with my namespaces?". The Applications are in `tenants-acme`.

The assistant can help with secrets only in the sense of showing you how to seal them. Never paste a secret value into the chat; seal it in your own terminal as described in [Secrets](secrets.md).

## Reading events

Events say why something does not run. Look at them when an app stays `Progressing`, when a pod does not start or when it restarts.

| You see | Usually means |
|---|---|
| Pod `Pending` | The pod has no place to run: no server has room for it, the volume of the pod is tied to a server that is unavailable, or it asks for something the platform does not have, such as a GPU. The event says which. A quota that is used up does not leave pods `Pending`: it refuses to create them, see `FailedCreate` below. |
| `CrashLoopBackOff` | The container starts and exits again and again. Read its logs for the error the app printed before it exited. |
| `ImagePullBackOff` or `ErrImagePull` | The image name or tag is wrong, or the registry needs credentials; see [Private images](secrets.md#private-images). |
| `FailedCreate` on a ReplicaSet, StatefulSet, DaemonSet or Job | The controller could not create the pods. The message names the reason: your quota (`exceeded quota`), the container defaults (a memory request that differs from the limit), or a pod rule such as the security context; see [Limits](limits.md) and [Workload requirements](workload-requirements.md). |

The `FailedCreate` event is on the ReplicaSet, not on the Deployment: in the resource tree, open the newest ReplicaSet of the Deployment. With the assistant, ask for the events of the namespace.

## What you cannot do

- You cannot open a shell in a container, forward ports to your computer, or see live CPU and memory usage. Debug through logs and events, and by shipping log lines or a health endpoint in your app.
- Logs are live only: you see them while the pod exists. A pod that was replaced takes its logs with it. The platform keeps no metrics or log history for your apps; see [Support](support.md#contact) for what is planned.
- You can see only your own namespaces `acme-*` and `tenants-acme`, nothing of other tenants or of the platform.
