import struct

with open('assets/models/palm_pilot_ssd_mobilenet_v2_compatible.tflite', 'rb') as f:
    buf = f.read()

def get_string(offset):
    length = struct.unpack('<I', buf[offset:offset+4])[0]
    return buf[offset+4:offset+4+length].decode('utf-8', errors='ignore')

root_offset = struct.unpack('<I', buf[:4])[0]
vtable_offset = root_offset - struct.unpack('<i', buf[root_offset:root_offset+4])[0]
vtable_len = struct.unpack('<H', buf[vtable_offset:vtable_offset+2])[0]
vtable = [struct.unpack('<H', buf[vtable_offset+i*2:vtable_offset+i*2+2])[0] for i in range(vtable_len//2)]

sig_field = vtable[9]
sig_vec = root_offset + sig_field + struct.unpack('<I', buf[root_offset + sig_field : root_offset + sig_field + 4])[0]
num_sigs = struct.unpack('<I', buf[sig_vec:sig_vec+4])[0]

for s_i in range(num_sigs):
    s_offset = sig_vec + 4 + s_i * 4 + struct.unpack('<I', buf[sig_vec + 4 + s_i * 4 : sig_vec + 8 + s_i * 4])[0]
    s_vt_offset = s_offset - struct.unpack('<i', buf[s_offset:s_offset+4])[0]
    s_vt_len = struct.unpack('<H', buf[s_vt_offset:s_vt_offset+2])[0]
    s_vt = [struct.unpack('<H', buf[s_vt_offset+i*2:s_vt_offset+i*2+2])[0] for i in range(s_vt_len//2)]
    
    # signature key
    sig_key = get_string(s_offset + s_vt[4] + struct.unpack('<I', buf[s_offset + s_vt[4] : s_offset + s_vt[4] + 4])[0]) if len(s_vt) > 4 and s_vt[4] != 0 else ''
    print(f'Signature: {sig_key}')
    
    for map_name, field_idx in [('Inputs', 2), ('Outputs', 3)]:
        if len(s_vt) > field_idx and s_vt[field_idx] != 0:
            map_vec = s_offset + s_vt[field_idx] + struct.unpack('<I', buf[s_offset + s_vt[field_idx] : s_offset + s_vt[field_idx] + 4])[0]
            num_entries = struct.unpack('<I', buf[map_vec:map_vec+4])[0]
            print(f'  {map_name} ({num_entries}):')
            for e_i in range(num_entries):
                e_offset = map_vec + 4 + e_i * 4 + struct.unpack('<I', buf[map_vec + 4 + e_i * 4 : map_vec + 8 + e_i * 4])[0]
                e_vt_offset = e_offset - struct.unpack('<i', buf[e_offset:e_offset+4])[0]
                e_vt_len = struct.unpack('<H', buf[e_vt_offset:e_vt_offset+2])[0]
                e_vt = [struct.unpack('<H', buf[e_vt_offset+i*2:e_vt_offset+i*2+2])[0] for i in range(e_vt_len//2)]
                
                # TensorMap table: 0: name (string), 1: tensor_index (uint32)
                tensor_name = ''
                if len(e_vt) > 2 and e_vt[2] != 0:
                    name_offset = e_offset + e_vt[2] + struct.unpack('<I', buf[e_offset + e_vt[2] : e_offset + e_vt[2] + 4])[0]
                    tensor_name = get_string(name_offset)
                
                tensor_idx = 0
                if len(e_vt) > 3 and e_vt[3] != 0:
                    tensor_idx = struct.unpack('<I', buf[e_offset + e_vt[3] : e_offset + e_vt[3] + 4])[0]
                print(f'    Key: "{tensor_name}" -> Tensor Index: {tensor_idx}')
