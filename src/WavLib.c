/* WavLib.c
 * Michael McTernan, mm7323@bris.ac.uk
 * 17/02/00
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "WavLib.h"

#include "diagnostics.h"
#define Error(a) do { diagnosticsLog("ERROR", a); abort(); } while (0)

/* RIFF Definition */
/* Taken from Assignment handout
 */
typedef struct WAVHeader{     
        char riff[4];         /* "RIFF" 4 bytes */ 
        long TotLen;          /* Total length 4 bytes */ 
        char wavefmt[8];      /* "WAVEfmt " 8 bytes */ 
        long Len;             /* Remaining length 4 bytes */ 
        short format_tag;     /* Tag (1 = PCM) 2 bytes */ 
        short channels;       /* Mono=1 Stereo=2 2 bytes */ 
        long SamplesPerSec;   /* No samples/sec 4 bytes */ 
        long AvgBytesPerSec;  /* Average bytes/sec 4 bytes */ 
        short BlockAlign;     /* Block align 2 bytes */ 
        short wBitsPerSample; /* 8 or 16 bit 2 bytes */ 
        char data[4];         /* "data" 4 bytes */ 
        long datalen;         /* Raw data length 4 bytes */ 

} WAVHeader_t;

/* The structure for a cuepoint */
/* Found on the web
 */
typedef struct cuepoint {
  long dwName;
  long dwPosition;
  char fccChunk[4];
  long dwChunkStart;
  long dwBlockStart;
  long dwSampleOffset;
  struct cuepoint *Next;  /* This doesn't get saved to the file! */
} wavcuepoint_t;

/* The type for the ADT */
struct WAVInfo {
  WAVHeader_t WAVHead;
  long        CueCount,Elements;
  wavcuepoint_t *CueList,*CueEnd,*CueIterator;
  void       *RawData;
  FILE       *reader;
};


/* Needed for sparcs */
static void FixEndianS(short *n);
static void FixEndianL(long *n);

/*WAV_New*/
/* Create a new WAV file
 */
WAVInfo_t WAV_New(int Bits,int Channels,int SampleRate) {
  struct WAVInfo *W;

  if((W=(struct WAVInfo*)calloc(sizeof(struct WAVInfo),1))==NULL)
    Error("calloc failed");
  
  /* Create the header block */
  memcpy(W->WAVHead.riff,"RIFF",4);
  memcpy(W->WAVHead.wavefmt,"WAVEfmt ",8);
  memcpy(W->WAVHead.data,"data",4);
  W->WAVHead.format_tag=1;
  W->WAVHead.wBitsPerSample=Bits;
  W->WAVHead.channels=Channels;
  W->WAVHead.BlockAlign=Bits/8;
  W->WAVHead.Len=16;
  W->WAVHead.SamplesPerSec=SampleRate;
  W->WAVHead.AvgBytesPerSec=SampleRate*Channels*(Bits/8);

  return W;
}


/* Keep the file open until WAV_Free, without staging the entire PCM stream. */
WAVInfo_t WAV_OpenReader(const char *File) {
  struct WAVInfo *W;
  FILE  *f;

  W = calloc(1, sizeof(*W));
  if (!W) return NULL;
  f = fopen(File, "rb");
  if (!f) {
    free(W);
    return NULL;
  }

  WAVHeader_t *header = &W->WAVHead;
  if (fread(header, 1, sizeof(*header), f) != sizeof(*header) ||
      memcmp(header->riff, "RIFF", 4) || memcmp(header->wavefmt, "WAVEfmt ", 8) ||
      memcmp(header->data, "data", 4))
    goto failed;

  FixEndianS(&header->format_tag);
  FixEndianS(&header->channels);
  FixEndianS(&header->BlockAlign);
  FixEndianS(&header->wBitsPerSample);
  FixEndianL(&header->TotLen);
  FixEndianL(&header->Len);
  FixEndianL(&header->SamplesPerSec);
  FixEndianL(&header->AvgBytesPerSec);
  FixEndianL(&header->datalen);
  if (header->format_tag != 1 || header->channels <= 0 ||
      (header->wBitsPerSample != 8 && header->wBitsPerSample != 16) ||
      header->SamplesPerSec <= 0 || header->datalen <= 0 ||
      header->datalen % (header->channels * (header->wBitsPerSample / 8)) != 0)
    goto failed;

  W->reader = f;
  return W;

failed:
  fclose(f);
  WAV_Free(W);
  return NULL;
}

long WAV_MonoBytes(WAVInfo_t W) {
  return W->WAVHead.datalen / W->WAVHead.channels;
}

/* Keep the first channel, converting unsigned PCM8 to signed PCM8. Read
 * whole frames so that the final, shorter block needs no special handling. */
int WAV_ReadMono(WAVInfo_t W, void *output, size_t capacity) {
  unsigned char block[4096];
  unsigned char *dst = output;
  size_t sample = W->WAVHead.wBitsPerSample / 8;
  size_t stride = W->WAVHead.channels * sample;
  size_t remaining = W->WAVHead.datalen / stride;
  if (!W->reader || !dst || stride > sizeof(block) || capacity < remaining * sample)
    return 0;

  while (remaining) {
    size_t count = sizeof(block) / stride;
    if (count > remaining) count = remaining;
    if (fread(block, stride, count, W->reader) != count) return 0;
    for (size_t i = 0; i < count; ++i) {
      const unsigned char *src = block + i * stride;
      if (sample == 1) {
        *dst++ = *src ^ 0x80;
      } else {
        short value;
        memcpy(&value, src, sizeof(value));
        FixEndianS(&value);
        memcpy(dst, &value, sizeof(value));
        dst += sizeof(value);
      }
    }
    remaining -= count;
  }
  return 1;
}

/*WAV_AddCuePoint*/
/* Add a cue point to the list
 */
void WAV_AddCuePoint(struct WAVInfo *W,long Position) {
  wavcuepoint_t *c;

  if((c=(wavcuepoint_t *)malloc(sizeof(wavcuepoint_t)))==NULL)
    Error("malloc failed");

  memcpy(c->fccChunk,"data",4);

  c->dwName=++W->CueCount;
  c->dwChunkStart=0;     /* Has no meaning for PCMs */
  c->dwBlockStart=0;
  c->dwPosition=0;
  c->dwSampleOffset=Position; 
  c->Next=NULL;
    
  /* Add to the linked list */
  if(W->CueEnd!=NULL) {
    W->CueEnd->Next=c;
    W->CueEnd=c;
  }
  
  if(W->CueList==NULL) {
    W->CueList=c;
    W->CueEnd=c;
  }
  
}


/*WAV_GetCueCount*/
/* Return the number of cue points in the file
 */
int WAV_GetCueCount(WAVInfo_t W) {
  return W->CueCount;
}


/*WAV_CueIterate*/
/* Return each cue point sequentially.
 */
cuepoint_t WAV_CueIterate(WAVInfo_t W) {
  cuepoint_t NewCue;

  if(W->CueIterator==NULL) {
    NewCue.Name=-1;
    NewCue.Position=-1;
    W->CueIterator=W->CueList;
    return NewCue;
  }

  NewCue.Name=W->CueIterator->dwName;
  NewCue.Position=W->CueIterator->dwPosition;
  W->CueIterator=W->CueIterator->Next;
  
  return NewCue;
}


/*WAV_ResetIterator*/
/* Return each cue point sequentially.
 */
void WAV_ResetCueIterator(WAVInfo_t W) {
  W->CueIterator=W->CueList;
}


/*WAV_Write*/
/* Write the cue point list to the file
 */
void WAV_Write(WAVInfo_t W,char *Filename) {
  long Length;
  wavcuepoint_t *c;
  char Header[5]="cue ";
  FILE *f;

  /* Open the file for binary writes */
  if((f=fopen(Filename,"wb"))==NULL)
    Error("fopen failed");

  /* Write the WAV file header */
  if(fwrite(&W->WAVHead,1,sizeof(WAVHeader_t),f)!=sizeof(WAVHeader_t))
    Error("fwrite returned the wrong count");

  /* Now write all the data */
  if(fwrite(W->RawData,1,W->WAVHead.datalen,f)!=W->WAVHead.datalen)
    Error("fwrite on the data block failed");

  /* Check if there are cue points to write */
  if(W->CueCount>0) {

    /* Now write the cue points */
    /* First write the header */
    fwrite(Header,sizeof(char),4,f);
    Length=(sizeof(wavcuepoint_t)-sizeof(wavcuepoint_t *))*W->CueCount;
    Length+=2*sizeof(long);
    fwrite(&Length,sizeof(long),1,f);
    fwrite(&W->CueCount,sizeof(long),1,f);

    printf("Writing %ld cuepoints\n",W->CueCount);

    /* Now write the entries */
    c=W->CueList;

    while(c!=NULL) {
      fwrite(c,sizeof(wavcuepoint_t)-sizeof(wavcuepoint_t *),1,f);
      c=c->Next;
    }

  }

  /* Now update the total file length */
  W->WAVHead.TotLen=ftell(f)-sizeof(long)-4;
  rewind(f);
  if(fwrite(&W->WAVHead,1,sizeof(WAVHeader_t),f)!=sizeof(WAVHeader_t))
    Error("fwrite returned the wrong count");

  fclose(f);
}


/*WAV_Channels*/
/* Return number of channels in the sample
 */
int WAV_Channels(WAVInfo_t W) {
  return W->WAVHead.channels;
}

/*WAV_BitsPerSample*/
/* Return number of channels in the sample
 */
short WAV_BitsPerSample(WAVInfo_t W) {
  return W->WAVHead.wBitsPerSample;
}


/*WAV_SampleSpeed*/
/* Return sample frequency
 */
long WAV_SampleFreq(WAVInfo_t W) {
  return W->WAVHead.SamplesPerSec;
}


/*WAV_SetData*/
/* Take the data array and convert it
 *  back to the raw data format
 */
void WAV_SetData(WAVInfo_t W,void *Data, long Elements) {
  long t;
  
  switch(W->WAVHead.wBitsPerSample) {
  case 8:
  {
     unsigned char *CData=(unsigned char *)Data;

     W->WAVHead.datalen=Elements;

     if((W->RawData=realloc(W->RawData,W->WAVHead.datalen))==NULL)
       Error("realloc failed");

     for(t=0;t<Elements;t++) {
       ((unsigned char *)W->RawData)[t]=CData[t]+128;
     }
     break;
    
  }
  case 16:
  {
    short *SData=(short *)Data;

    W->WAVHead.datalen=Elements*sizeof(short);

    if((W->RawData=realloc(W->RawData,W->WAVHead.datalen))==NULL)
      Error("realloc failed");

    for(t=0;t<Elements;t++) {
      ((short *)W->RawData)[t]=SData[t];
      FixEndianS(&((short *)W->RawData)[t]);
    }
    break;
  }
  default:
    Error("Internal error: This sample file has an unsupported number of bits");
  }

}

/*WAV_Free*/
/* Free all memory associated with
 *  the wav file.
 */
void WAV_Free(WAVInfo_t W) {
  wavcuepoint_t *c,*d;

  c=W->CueList;

  while(c!=NULL) {
    d=c;
    c=c->Next;
    free(d);
  }
  
  if (W->reader) fclose(W->reader);
  free(W->RawData);
  free(W);
}


/*FixEndianS*/
/* Change the endian for a short
 */
static void FixEndianS(short *n) {
  short r=*n;
  
  #ifdef __sparc__
  ((char *)&r)[0]=((char *)n)[1];
  ((char *)&r)[1]=((char *)n)[0];
  #endif

 *n=r;
}


/*FixEndianL*/
/* Change the endian for a long
 */
static void FixEndianL(long *n) {
  long r=*n;
  
  #ifdef __sparc__
  ((char *)&r)[0]=((char *)n)[3];
  ((char *)&r)[1]=((char *)n)[2];
  ((char *)&r)[2]=((char *)n)[1];
  ((char *)&r)[3]=((char *)n)[0];
  #endif

 *n=r;
}

