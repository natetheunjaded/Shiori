"""Small reader for device Mach-O headers and embedded code directories."""
import struct
import plistlib

def slices(data):
    magic=struct.unpack_from('>I',data)[0]
    if magic==0xcafebabe:
        count=struct.unpack_from('>I',data,4)[0]
        for index in range(count):
            cpu,subtype,offset,size,alignment=struct.unpack_from('>5I',data,8+index*20)
            yield cpu,subtype,data[offset:offset+size]
    else:
        cpu,subtype=struct.unpack_from('<2I',data,4)
        yield cpu,subtype,data

def inspect(data):
    result=[]
    for cpu,subtype,binary in slices(data):
        magic=struct.unpack_from('<I',binary)[0]
        if magic not in (0xfeedface,0xfeedfacf): raise ValueError('Not a Mach-O executable')
        count=struct.unpack_from('<I',binary,16)[0]
        offset=32 if magic==0xfeedfacf else 28
        item={'arch':{12:'armv7',0x100000c:'arm64'}.get(cpu,str(cpu)),'commands':[],'codeDirectories':[]}
        for index in range(count):
            command,size=struct.unpack_from('<2I',binary,offset)
            if size<8 or offset+size>len(binary): raise ValueError('Invalid load command')
            item['commands'].append(command)
            if command==0x25:
                minimum,sdk=struct.unpack_from('<2I',binary,offset+8)
                item['minimumOS']=minimum
                item['sdk']=sdk
            if command==0x1d:
                start,length=struct.unpack_from('<2I',binary,offset+8)
                blob=binary[start:start+length]
                signature_magic,total,entries=struct.unpack_from('>3I',blob)
                if signature_magic!=0xfade0cc0 or total>len(blob): raise ValueError('Invalid embedded signature')
                for entry in range(entries):
                    slot,location=struct.unpack_from('>2I',blob,12+entry*8)
                    submagic,subsize=struct.unpack_from('>2I',blob,location)
                    if submagic==0xfade0c02:
                        version,flags=struct.unpack_from('>2I',blob,location+8)
                        hash_size,hash_type,platform,page_size=struct.unpack_from('>4B',blob,location+36)
                        item['codeDirectories'].append({'version':version,'flags':flags,'hashType':hash_type,'pageSize':1<<page_size,'slot':slot})
                    elif submagic==0xfade7171:
                        item['entitlements']=plistlib.loads(blob[location+8:location+subsize].rstrip(b'\0'))
            offset+=size
        result.append(item)
    return result

if __name__=='__main__':
    import json,pathlib,sys
    print(json.dumps(inspect(pathlib.Path(sys.argv[1]).read_bytes()),indent=2))
