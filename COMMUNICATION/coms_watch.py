import sys, time
import paho.mqtt.client as mqtt

BROKER = "127.0.0.1"
PORT = 1883
TOPICS = [("notes/2026-12-22/#", 1), ("mentions/all", 1), ("inbox/desktop-081g9oh/#", 1)]
WAIT = 10

received = []

def on_connect(c, u, flags, rc, props=None):
    print("connect rc=%s" % rc, flush=True)
    if rc == 0:
        c.subscribe(TOPICS)

def on_message(c, u, msg):
    received.append((msg.topic, msg.payload))
    print("MSG topic=%s len=%d retain=%s qos=%s" % (msg.topic, len(msg.payload), msg.retain, msg.qos), flush=True)

try:
    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
except AttributeError:
    c = mqtt.Client()
c.on_connect = on_connect
c.on_message = on_message
c.connect(BROKER, PORT, 60)
c.loop_start()
t0 = time.time()
while time.time() - t0 < WAIT and not received:
    time.sleep(0.2)
time.sleep(0.5)
c.loop_stop()
try: c.disconnect()
except Exception: pass

print("TOTAL %d message(s)" % len(received), flush=True)
for topic, payload in received:
    print("TOPIC::" + topic)
    sys.stdout.write(payload.decode("utf-8", "replace"))
    print("")
    print("----")
