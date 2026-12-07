---- MODULE MeetingDenoising ----
EXTENDS Naturals
CONSTANTS Limit, Delay
VARIABLES received, emitted, phase
vars == <<received, emitted, phase>>
Init == /\ received = 0 /\ emitted = 0 /\ phase = "capture"
Append == /\ phase = "capture" /\ received < Limit
          /\ received' = received + 1
          /\ emitted' = IF received >= Delay THEN emitted + 1 ELSE emitted
          /\ UNCHANGED phase
Stop == /\ phase = "capture" /\ phase' = "drain" /\ UNCHANGED <<received, emitted>>
Drain == /\ phase = "drain" /\ emitted < received
         /\ emitted' = emitted + 1 /\ UNCHANGED <<received, phase>>
Done == /\ phase = "drain" /\ emitted = received /\ phase' = "closed"
        /\ UNCHANGED <<received, emitted>>
Next == Append \/ Stop \/ Drain \/ Done
Spec == Init /\ [][Next]_vars /\ WF_vars(Drain) /\ WF_vars(Done)
Conservation == emitted <= received /\ received <= emitted + Delay
Closed == phase = "closed" => emitted = received
Terminates == phase = "drain" ~> phase = "closed"
====
